import AppKit

/// Talks to Apple's Terminal app through its own scripting: showing a tab, reading it and typing into it.
/// macOS asks once whether Pocket may control Terminal.
nonisolated enum AppleTerminal {
    static let app = "com.apple.Terminal"

    static func ownsTerminal(of process: ProcessList.Entry) -> Bool {
        guard let owner = ProcessList.terminalOwner(of: process) else { return false }
        return ProcessList.path(of: owner.pid)?.hasSuffix("/Terminal.app/Contents/MacOS/Terminal") == true
    }

    /// The app comes first, as switching to it puts the window used last back in front.
    /// So if picking the tab isn't allowed, you are at least in the right app.
    @concurrent static func show(_ device: String) async throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { throw AgentError.noTerminal }
        await AppWindow.bringForward(url)
        _ = try run("w.miniaturized = false; t.selected = true; w.index = 1; return 'ok'", device)
    }

    @concurrent static func requireEmptyClaudePrompt(_ device: String) async throws {
        switch claudePrompt(on: try run("return 'ok' + t.contents()", device)) {
        case .empty: return
        // Terminal gives plain text, so Claude's grey suggestion looks the same as something typed.
        case .hasText: throw SendError.draftOrSuggestion
        case .notFound: throw SendError.unreadablePrompt
        }
    }

    /// Types the text and presses Return.
    @concurrent static func type(_ text: String, into device: String) async throws {
        // Keys such as Escape or Control-C are characters too, and would do something else than type.
        let plain = String(String.UnicodeScalarView(text.unicodeScalars.map {
            $0 != "\n" && $0.properties.generalCategory == .control ? " " : $0
        }))
        _ = try run("T.doScript(a[1], { in: t }); return 'ok'", device, plain)
    }

    enum Prompt { case empty, hasText, notFound }

    /// Claude's prompt is the last line starting with ❯, right under a line drawn across the screen.
    /// It ends at the next such line.
    static func claudePrompt(on screen: String) -> Prompt {
        let lines = screen.split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let start = lines.lastIndex(where: { $0.hasPrefix("❯") }), start > 0, lines[start - 1].hasPrefix("──"),
              let end = lines[start...].firstIndex(where: { $0.hasPrefix("──") })
        else { return .notFound }
        let typed = [String(lines[start].dropFirst())] + lines[(start + 1)..<end]
        return typed.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } ? .empty : .hasText
    }

    /// Runs `action` on the tab `t` in window `w`, and gives back what it returns after "ok".
    /// Finished tabs keep their old device's name, which macOS gives out again. So the tab must be busy too.
    private static func run(_ action: String, _ device: String, _ text: String = "") throws -> String {
        let script = """
        function run(a) {
            const T = Application('\(app)');
            try {
                for (const w of T.windows()) {
                    let tabs;
                    try { tabs = w.tabs() } catch (e) { continue }
                    for (const t of tabs) { if (t.tty() === a[0] && t.busy()) { \(action) } }
                }
                return 'missing';
            } catch (e) { return e.errorNumber === -1743 ? 'denied' : 'failed' }
        }
        """
        // Long enough to answer when macOS asks whether Pocket may control Terminal.
        let output = CommandLineTool.run("/usr/bin/osascript", ["-l", "JavaScript", "-e", script, device, text], timeout: 60)
        let reply = output.map { String(decoding: $0, as: UTF8.self) } ?? ""
        if reply.hasPrefix("ok") { return String(reply.dropFirst(2)) }
        throw reply.hasPrefix("denied") ? AgentError.terminalDenied : reply.hasPrefix("missing") ? AgentError.noTerminal : AgentError.terminalRefused
    }
}

/// Runs other programs' command line tools.
nonisolated enum CommandLineTool {
    /// Nil if it failed. Blocks, so only call it away from the main thread.
    static func run(_ tool: String, _ arguments: [String], timeout: TimeInterval) -> Data? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        // Don't wait forever if the other app is stuck.
        let stop = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
        let data = try? output.fileHandleForReading.readToEnd()
        process.waitUntilExit()
        stop.cancel()
        return process.terminationStatus == 0 ? data ?? Data() : nil
    }
}
