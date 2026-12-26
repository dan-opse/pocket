import AppKit

/// The terminal tab an agent lives in, for apps that let Pocket reach one exact tab.
/// To support another app, add a case here and its steps below. Agents anywhere else have no place,
/// and Pocket can only bring their app forward.
nonisolated enum AgentPlace: Hashable, Sendable {
    /// Orca's id for the tab.
    case orca(String)
    /// The tab's terminal device in Apple's Terminal, such as /dev/ttys004.
    case appleTerminal(String)

    /// Nil if the program isn't in a tab Pocket can reach.
    static func find(for process: ProcessList.Entry) -> AgentPlace? {
        // Orca comes first, as its id is there even inside tmux.
        if let terminal = Orca.terminal(of: process.pid) { return .orca(terminal) }
        if AppleTerminal.ownsTerminal(of: process), let device = process.terminalPath { return .appleTerminal(device) }
        return nil
    }

    /// Whether the tab itself is what this program runs in. Inside tmux or screen a program has a
    /// terminal of its own, and keeps running there while the tab shows something else.
    func isDirect(for process: ProcessList.Entry) -> Bool {
        switch self {
        case .orca: Orca.ownsTerminal(of: process)
        case .appleTerminal(let device): AppleTerminal.ownsTerminal(of: process) && process.terminalPath == device
        }
    }

    var orcaTerminal: String? {
        if case .orca(let terminal) = self { terminal } else { nil }
    }

    /// Why this kind of agent can't be sent messages here. Nil if it can.
    func obstacle(for kind: AgentKind) -> String? {
        switch self {
        case .orca: nil
        // Pocket reads the prompt first to see that it is empty, and only knows what Claude's looks like.
        case .appleTerminal: kind == .claude ? nil : "In Terminal, replying from here only works for Claude so far."
        }
    }

    func show() async throws {
        switch self {
        case .orca(let terminal): try await Orca.show(terminal)
        case .appleTerminal(let device): try await AppleTerminal.show(device)
        }
    }

    /// Refuses unless an agent is in this tab with nothing typed at its prompt.
    func requireReady(for kind: AgentKind) async throws {
        switch self {
        case .orca(let terminal):
            try await Orca.requireAgent(in: terminal)
            try await Orca.requireEmptyPrompt(terminal, mayShowSuggestion: kind == .claude)
        case .appleTerminal(let device):
            guard kind == .claude else { throw SendError.notInFront }
            try await AppleTerminal.requireEmptyClaudePrompt(device)
        }
    }

    /// Types the text and presses Return.
    func type(_ text: String) async throws {
        switch self {
        case .orca(let terminal): try await Orca.type(text, into: terminal)
        case .appleTerminal(let device): try await AppleTerminal.type(text, into: device)
        }
    }
}

/// Finds the app an agent runs in, for agents without a place.
nonisolated enum AppWindow {
    /// Brings forward the terminal, editor or chat app that started this program. It can't pick the tab.
    /// Editors that have `editorFolder` open show that window, as they can have several.
    @concurrent static func showApp(owning pid: pid_t, editorFolder: String?) async throws {
        guard let app = app(owning: pid) else { throw AgentError.noTerminal }
        var isFolder: ObjCBool = false
        if let editorFolder, FileManager.default.fileExists(atPath: editorFolder, isDirectory: &isFolder), isFolder.boolValue {
            let options = NSWorkspace.OpenConfiguration()
            options.activates = true
            let folder = URL(filePath: editorFolder, directoryHint: .isDirectory)
            if (try? await NSWorkspace.shared.open([folder], withApplicationAt: app, configuration: options)) != nil { return }
        }
        await bringForward(app)
    }

    private static func app(owning pid: pid_t) -> URL? {
        var current = pid
        // The limit guards against a loop, since programs can come and go while we look.
        for _ in 0..<50 {
            if let app = NSRunningApplication(processIdentifier: current), app.activationPolicy == .regular,
               let url = app.bundleURL { return url }
            if let url = openApp(containing: current) { return url }
            guard let parent = ProcessList.entry(for: current)?.parent, parent > 1 else { break }
            current = parent
        }
        return nil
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
    case draftOrSuggestion
    case unreadablePrompt

    var errorDescription: String? {
        switch self {
        case .gone: "This agent has closed, so nothing was sent."
        case .notInFront: "This agent is paused or something else is using its terminal, so nothing was sent."
        case .nested: "This agent runs inside tmux or a similar tool, so Pocket can't be sure a message would reach it. Nothing was sent."
        case .draft: "There is unsent text in this agent's prompt. Send or clear it there first."
        case .draftOrSuggestion: "There is text in Claude's prompt, either unsent or Claude's own suggestion. Nothing was sent. Reply in its window."
        case .unreadablePrompt: "Pocket couldn't see an empty prompt in this tab, so nothing was sent."
        }
    }
}
