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
    /// The Orca terminal it runs in, if it does.
    var terminal: String? = nil
    /// Whether it runs inside tmux or the like, so the Orca tab may be showing something else.
    var isNested = false

    /// What can't change while a program runs, kept so each one is only asked once.
    struct Facts {
        var startedAt: Date
        var name: String
        var kind: AgentKind?
        var terminal: String?
        var isNested: Bool
    }

    /// Finds every agent that has a terminal. Desktop apps' helpers and background services have none.
    static func all(known: inout [pid_t: Facts]) -> [AgentProcess] {
        let everything = ProcessList.all()
        let parents = Dictionary(everything.map { ($0.pid, $0.parent) }, uniquingKeysWith: { first, _ in first })
        var kinds: [pid_t: AgentKind] = [:]
        var facts: [pid_t: Facts] = [:]
        for process in everything where process.hasTerminal {
            var fact = known[process.pid]
            if fact?.startedAt != process.startedAt || fact?.name != process.name {
                let arguments = ProcessList.arguments(of: process.pid)
                // Nothing to read means it is just starting or ending, so ask again next time.
                guard !arguments.isEmpty else { continue }
                let kind = kind(ofArguments: arguments)
                let terminal = kind == nil ? nil : Orca.terminal(of: process.pid)
                fact = Facts(
                    startedAt: process.startedAt, name: process.name, kind: kind, terminal: terminal,
                    isNested: terminal != nil && !Orca.ownsTerminal(of: process)
                )
            }
            facts[process.pid] = fact
            kinds[process.pid] = fact?.kind
        }
        known = facts
        return everything.compactMap { process in
            guard let kind = kinds[process.pid] else { return nil }
            let top = topAgent(above: process.pid, parents: parents, kinds: kinds)
            return AgentProcess(
                pid: process.pid,
                kind: kind,
                folder: ProcessList.folder(of: process.pid),
                startedAt: process.startedAt,
                topPid: top,
                // An agent started by a different one only inherited that one's terminal id. A program
                // starting a copy of itself, as Codex and Gemini do, is still the one in the tab.
                terminal: top == process.pid || kinds[top] == kind ? facts[process.pid]?.terminal : nil,
                isNested: facts[process.pid]?.isNested ?? false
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
