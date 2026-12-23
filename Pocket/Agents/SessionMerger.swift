import Foundation

/// Turns hook notes and running programs into one list with each agent in it once.
nonisolated enum SessionMerger {
    /// How long a finished session says so before it goes back to just being open.
    static let doneLasts: TimeInterval = 10 * 60

    static func merge(notes: [SessionNote], processes: [AgentProcess], now: Date) -> [AgentSession] {
        let byPid = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let hooked = latestPerTerminal(notes, byPid)
        let open = processes.filter { process in
            process.topPid == process.pid && !hooked.contains { covers($0, process, byPid) }
        }
        // Working out real paths costs a little, and only noted sessions need them.
        let windows = hooked.isEmpty ? [] : Set(processes.map { Window(kind: $0.kind, folder: $0.folder) })
        let noted = hooked.compactMap { note in
            let session = session(from: note, byPid[note.pid], now: now)
            // A background service outlives its windows, so a resting session may have nothing left on screen.
            let hasWindow = byPid[note.pid] != nil || windows.contains(Window(kind: note.kind, folder: note.folder))
            return session.state == .idle && !hasWindow ? nil : session
        }
        return (noted + open.map(session)).sorted(by: isMoreUrgent)
    }

    /// Recognises an agent's window when its notes come from a background service instead.
    private struct Window: Hashable {
        var kind: AgentKind
        var folder: String?

        init(kind: AgentKind, folder: String?) {
            self.kind = kind
            // The same folder can be written two ways, such as /tmp and /private/tmp.
            self.folder = folder.map { URL(filePath: $0).resolvingSymlinksInPath().path }
        }
    }

    /// A terminal shows one session at a time, so an older note from the same agent is left over.
    /// A background service can run many at once, so all of its notes count.
    private static func latestPerTerminal(_ notes: [SessionNote], _ byPid: [pid_t: AgentProcess]) -> [SessionNote] {
        let inTerminal = notes.filter { byPid[$0.pid] != nil }
        let latest = Dictionary(grouping: inTerminal, by: \.pid).values.compactMap { notes in
            notes.max { ($0.updatedAt, -$0.state.priority) < ($1.updatedAt, -$1.state.priority) }
        }
        return latest + notes.filter { byPid[$0.pid] == nil }
    }

    /// Whether this note is about this program, so it shouldn't be listed a second time.
    private static func covers(_ note: SessionNote, _ process: AgentProcess, _ byPid: [pid_t: AgentProcess]) -> Bool {
        if let writer = byPid[note.pid] { return writer.topPid == process.pid && writer.kind == process.kind }
        // Only these run their sessions in a service. Any other note is from an app, such as an editor.
        guard [.codex, .grok, .opencode].contains(note.kind) else { return false }
        return Window(kind: note.kind, folder: note.folder) == Window(kind: process.kind, folder: process.folder)
    }

    private static func session(from note: SessionNote, _ process: AgentProcess?, now: Date) -> AgentSession {
        let isOldNews = note.state == .done && now.timeIntervalSince(note.updatedAt) > doneLasts
        return AgentSession(
            id: note.id,
            // cursor-agent can be Grok under another name. Show the name it was started with.
            kind: process?.kind ?? note.kind,
            state: isOldNews ? .idle : note.state,
            folder: note.folder,
            detail: note.detail,
            updatedAt: note.updatedAt,
            pid: note.pid
        )
    }

    private static func session(from process: AgentProcess) -> AgentSession {
        AgentSession(
            id: "process-\(process.pid)", kind: process.kind, state: .running,
            folder: process.folder, detail: nil, updatedAt: process.startedAt, pid: process.pid
        )
    }

    private static func isMoreUrgent(_ a: AgentSession, _ b: AgentSession) -> Bool {
        if a.state.priority != b.state.priority { return a.state.priority < b.state.priority }
        if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
        return a.id < b.id
    }
}
