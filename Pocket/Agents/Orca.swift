import AppKit

/// Talks to the Orca app through its command line tool: tab names, showing a tab, and typing into one.
nonisolated enum Orca {
    private static let app = "com.stablyai.orca"

    /// Orca gives each terminal an id, and every program started in it can see that id.
    static func terminal(of pid: pid_t) -> String? {
        guard let id = ProcessList.environmentValue("ORCA_TERMINAL_HANDLE", of: pid),
              id.hasPrefix("term_"), id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "_-".contains($0)) })
        else { return nil }
        return id
    }

    /// Whether the terminal this program runs in is the Orca tab itself. Inside tmux or screen a program
    /// has a terminal of its own, and keeps running there while the tab shows something else.
    static func ownsTerminal(of process: ProcessList.Entry) -> Bool {
        var current = process
        // The limit guards against a loop, since programs can come and go while we look.
        for _ in 0..<50 {
            guard let parent = ProcessList.entry(for: current.parent) else { return false }
            // The first one outside the terminal is the program that opened it.
            if parent.terminalDevice != process.terminalDevice { return parent.name.lowercased().hasPrefix("orca") }
            current = parent
        }
        return false
    }

    /// Every tab's name, by terminal id.
    @concurrent static func tabNames() async -> [String: String]? {
        struct Reply: Decodable {
            struct Result: Decodable { var terminals: [Terminal] }
            struct Terminal: Decodable { var handle: String; var title: String? }
            var result: Result
        }
        guard let data = run(["terminal", "list", "--json"]),
              let reply = try? JSONDecoder().decode(Reply.self, from: data)
        else { return nil }
        // Agents Orca starts by itself get a code for a name. Claude's own name says more.
        let named = reply.result.terminals.filter { $0.title?.isEmpty == false && $0.title?.hasPrefix("worker-task_") == false }
        return Dictionary(named.map { ($0.handle, $0.title ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    @concurrent static func show(_ terminal: String) async throws {
        guard run(["terminal", "switch", "--terminal", terminal, "--json"]) != nil else { throw AgentError.orcaRefused }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) { await AppWindow.bringForward(url) }
    }

    /// Refuses if something is already typed at the prompt, as a message would be added to it and both sent.
    ///
    /// Claude suggests your next message in grey, and Orca reports that as typed text too. A suggestion
    /// vanishes as soon as anything is typed. So this types a space, looks again, and takes the space back.
    @concurrent static func requireEmptyPrompt(_ terminal: String, mayShowSuggestion: Bool) async throws {
        guard try hasDraft(screen(of: terminal)) else { return }
        guard mayShowSuggestion else { throw SendError.draft }
        guard press(" ", in: terminal) else { throw AgentError.orcaRefused }
        let isSuggestion = await draftVanishes(in: terminal)
        // Whatever was found, the space has to go again before anything else is typed.
        guard press("\u{7F}", in: terminal) else { throw AgentError.orcaRefused }
        guard isSuggestion else { throw SendError.draft }
    }

    /// Refuses if Orca sees no agent in this tab. A terminal id can be copied along with the rest of a
    /// shell's settings, and would then lead to some other tab, where a shell would run the message.
    @concurrent static func requireAgent(in terminal: String) async throws {
        struct Reply: Decodable {
            struct Result: Decodable { var terminal: Tab }
            struct Tab: Decodable { var agentIdentity: String? }
            var result: Result
        }
        guard let data = run(["terminal", "show", "--terminal", terminal, "--json"]) else { throw AgentError.orcaRefused }
        guard try JSONDecoder().decode(Reply.self, from: data).result.terminal.agentIdentity != nil else { throw SendError.notInFront }
    }

    private static func draftVanishes(in terminal: String) async -> Bool {
        // The agent needs a moment to redraw.
        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(200))
            if (try? hasDraft(screen(of: terminal))) == false { return true }
        }
        return false
    }

    private static func screen(of terminal: String) throws -> Data {
        guard let data = run(["terminal", "read", "--terminal", terminal, "--screen", "--json"]) else {
            throw AgentError.orcaRefused
        }
        return data
    }

    /// Types one key without pressing Return.
    private static func press(_ key: String, in terminal: String) -> Bool {
        run(["terminal", "send", "--terminal", terminal, "--text=\(key)", "--json"]) != nil
    }

    /// Reads Orca's answer about a screen, which leaves the draft out when there is none.
    static func hasDraft(_ reply: Data) throws -> Bool {
        struct Reply: Decodable {
            struct Result: Decodable { var terminal: Screen }
            struct Screen: Decodable { var draft: String? }
            var result: Result
        }
        return try JSONDecoder().decode(Reply.self, from: reply).result.terminal.draft?.isEmpty == false
    }

    /// Types the text and presses Return.
    @concurrent static func type(_ text: String, into terminal: String) async throws {
        // One word, so that text starting with a dash isn't taken for an option.
        guard run(["terminal", "send", "--terminal", terminal, "--text=\(text)", "--enter", "--json"]) != nil else {
            throw AgentError.orcaRefused
        }
    }

    /// Nil if it failed. Blocks, so only call it away from the main thread.
    private static func run(_ arguments: [String]) -> Data? {
        let places = ["/Applications/Orca.app/Contents/Resources/bin/orca", "/usr/local/bin/orca"]
        guard let tool = places.first(where: FileManager.default.isExecutableFile) else { return nil }
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        // Don't wait forever if Orca is stuck.
        let timeout = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: timeout)
        let data = try? output.fileHandleForReading.readToEnd()
        process.waitUntilExit()
        timeout.cancel()
        return process.terminationStatus == 0 ? data ?? Data() : nil
    }
}

/// Finds the app an agent runs in, for agents outside Orca.
nonisolated enum AppWindow {
    /// Brings forward the terminal, editor or chat app that started this program. It can't pick the tab.
    @concurrent static func showApp(owning pid: pid_t) async throws {
        var current = pid
        // The limit guards against a loop, since programs can come and go while we look.
        for _ in 0..<50 {
            if let app = NSRunningApplication(processIdentifier: current), app.activationPolicy == .regular,
               let url = app.bundleURL { return await bringForward(url) }
            if let url = openApp(containing: current) { return await bringForward(url) }
            guard let parent = ProcessList.entry(for: current)?.parent, parent > 1 else { break }
            current = parent
        }
        throw AgentError.noTerminal
    }

    /// The open app that this program's file is inside of. Chat apps start agents through hidden helpers,
    /// which may no longer have the app itself as a parent.
    private static func openApp(containing pid: pid_t) -> URL? {
        guard let path = ProcessList.path(of: pid), let end = path.range(of: ".app/") else { return nil }
        let outermost = path[..<end.lowerBound] + ".app"
        return NSWorkspace.shared.runningApplications.first {
            $0.activationPolicy == .regular && $0.bundleURL?.path == String(outermost)
        }?.bundleURL
    }

    /// Pocket is never the active app, and macOS only lets those switch apps by opening them.
    static func bringForward(_ app: URL) async {
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: options)
    }
}

/// Why a message wasn't typed.
nonisolated enum SendError: LocalizedError {
    case gone
    case notInFront
    case nested
    case draft

    var errorDescription: String? {
        switch self {
        case .gone: "This agent has closed, so nothing was sent."
        case .notInFront: "This agent is paused or something else is using its terminal, so nothing was sent."
        case .nested: "This agent runs inside tmux or a similar tool, so Pocket can't be sure a message would reach it. Nothing was sent."
        case .draft: "There is unsent text in this agent's prompt. Send or clear it there first."
        }
    }
}
