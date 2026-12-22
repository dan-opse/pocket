import Darwin
import Foundation

/// An agent running in a terminal, found by looking through the Mac's programs.
nonisolated struct AgentProcess: Equatable, Sendable {
    var pid: pid_t
    var kind: AgentKind
    var folder: String?
    var startedAt: Date
    /// The agent that started this one, going up as far as possible. Its own pid if none did.
    /// Gemini and Codex start copies of themselves, and one agent can call another.
    var topPid: pid_t

    /// Finds every agent that has a terminal. Desktop apps' helpers and background services have none.
    static func all() -> [AgentProcess] {
        let everything = ProcessList.all()
        let parents = Dictionary(everything.map { ($0.pid, $0.parent) }, uniquingKeysWith: { first, _ in first })
        var kinds: [pid_t: AgentKind] = [:]
        for process in everything where process.hasTerminal {
            kinds[process.pid] = kind(ofArguments: ProcessList.arguments(of: process.pid))
        }
        return everything.compactMap { process in
            guard let kind = kinds[process.pid] else { return nil }
            return AgentProcess(
                pid: process.pid,
                kind: kind,
                folder: ProcessList.folder(of: process.pid),
                startedAt: process.startedAt,
                topPid: topAgent(above: process.pid, parents: parents, kinds: kinds)
            )
        }
    }

    /// Works out the agent from the command that started it, such as ["node", "/opt/homebrew/bin/gemini"].
    static func kind(ofArguments arguments: [String]) -> AgentKind? {
        var names = arguments.prefix(3).map { ($0 as NSString).lastPathComponent }
        if let runner = names.first, ["node", "bun"].contains(runner) {
            names.removeFirst()
            // Skip an option for node itself, such as --max-old-space-size.
            if names.first?.hasPrefix("-") == true { names.removeFirst() }
        }
        guard let program = names.first else { return nil }
        // These run in the background for other programs, even when started from a terminal.
        let services: Set = ["app-server", "mcp-server", "mcp", "serve", "service", "host-server", "acp", "daemon"]
        if names.count > 1, services.contains(names[1]) { return nil }

        switch program {
        case "claude": return .claude
        case "codex", "codex.js": return .codex
        case "gemini", "gemini.js": return .gemini
        case "grok": return .grok
        case "cursor-agent": return .cursor
        case "opencode": return .opencode
        default: return nil
        }
    }

    private static func topAgent(above pid: pid_t, parents: [pid_t: pid_t], kinds: [pid_t: AgentKind]) -> pid_t {
        var top = pid
        var current = pid
        // The limit guards against a loop, since programs can come and go while we look.
        for _ in 0..<50 {
            guard let parent = parents[current], parent > 1 else { break }
            if kinds[parent] != nil { top = parent }
            current = parent
        }
        return top
    }
}
