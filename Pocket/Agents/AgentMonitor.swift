import Foundation

/// Watches every agent on this Mac, from the notes their hooks write and from the programs running.
@Observable
final class AgentMonitor {
    /// Most urgent first.
    private(set) var sessions: [AgentSession]

    @ObservationIgnored private let installer: HookInstaller
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let requests: URL
    /// Tells the hook that Pocket is open, so it is worth waiting for an answer.
    @ObservationIgnored private let openMarker: URL
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    /// Everything found last time, including what the user dismissed.
    @ObservationIgnored private var found: [AgentSession] = []
    /// Session id, and when that session had last changed at the time it was dismissed.
    @ObservationIgnored private var dismissed: [String: Date] = [:]
    /// Requests answered here, hidden until the hook has passed the answer on.
    @ObservationIgnored private var answered: Set<AgentRequest.ID> = []
    /// Orca's tab names by terminal, and when they were last asked for.
    @ObservationIgnored private var tabNames: [String: String] = [:]
    @ObservationIgnored private var namesAskedAt = Date.distantPast
    @ObservationIgnored private var namesTask: Task<Void, Never>?

    /// Tests pass a temporary home folder here.
    init(sessions: [AgentSession] = [], home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.sessions = sessions
        installer = HookInstaller(home: home)
        folder = home.appending(path: ".pocket/sessions")
        requests = home.appending(path: ".pocket/requests")
        openMarker = home.appending(path: ".pocket/answering")
    }

    func start() {
        guard tasks.isEmpty else { return }
        installer.updateInstalledFiles()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? "\(getpid())\n".write(to: openMarker, atomically: true, encoding: .utf8)

        // Both reasons to look go through one queue. Extra ones that arrive during a look become a single next look.
        let (looks, queue) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        watcher = FolderWatcher(folder) { queue.yield() }
        let everyFewSeconds = Task {
            while !Task.isCancelled {
                queue.yield()
                try? await Task.sleep(for: .seconds(3))
            }
        }
        let looking = Task { [weak self, folder, requests] in
            for await _ in looks {
                let found = await Self.look(in: folder, requests: requests)
                guard !Task.isCancelled else { return }
                self?.update(found)
                self?.refreshTabNames()
            }
        }
        tasks = [everyFewSeconds, looking]
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
        watcher = nil
        namesTask?.cancel()
        namesTask = nil
        namesAskedAt = .distantPast
        try? FileManager.default.removeItem(at: openMarker)
        // Otherwise an alert you have since answered would show again at the next start.
        found = []
        sessions = []
    }

    /// Hides a finished or waiting session until it changes again.
    func dismiss(_ session: AgentSession) {
        dismissed[session.id] = session.updatedAt
        publish()
    }

    // MARK: Talking back

    func answer(_ request: AgentRequest, _ answer: AgentRequest.Answer) throws {
        try request.send(answer, in: requests)
        answered.insert(request.id)
        publish()
    }

    /// Brings the agent's own window to the front.
    func show(_ session: AgentSession) async throws {
        if let terminal = session.terminal {
            try await Orca.show(terminal)
        } else {
            try await AppWindow.showApp(owning: session.pid)
        }
    }

    /// Types a message to an agent that is resting. If a question were on its screen,
    /// pressing Return would answer that question instead, so this checks again right before.
    func send(_ message: String, to session: AgentSession) async throws {
        guard let terminal = session.terminal else { throw AgentError.noTerminal }
        guard Self.isResting(session), found.first(where: { $0.id == session.id })?.state != .needsApproval else {
            throw AgentError.busy
        }
        try await Orca.type(message, into: terminal)
    }

    private static func isResting(_ session: AgentSession) -> Bool {
        if session.kind == .claude { return ClaudeSessionFile.read(pid: session.pid)?.status == "idle" }
        return [.idle, .done].contains(session.state)
    }

    // MARK: Looking

    /// Runs away from the main thread, so the notch never stutters.
    @concurrent private static func look(in folder: URL, requests: URL) async -> [AgentSession] {
        // Notes first: a program that starts in between is then listed as open, never missed.
        let notes = SessionNote.readAll(in: folder)
        let open = AgentRequest.readAll(in: requests)
        return SessionMerger.merge(notes: notes, processes: AgentProcess.all(), now: .now).map { session in
            var session = session
            session.terminal = Orca.terminal(of: session.pid)
            if session.kind == .claude { session.title = ClaudeSessionFile.read(pid: session.pid)?.name }
            if session.state == .needsApproval { session.request = open.first { $0.sessionID == session.id } }
            return session
        }
    }

    /// Asks Orca now and then, as each time costs a little power. Sooner if a new tab has appeared.
    private func refreshTabNames() {
        let terminals = found.compactMap(\.terminal)
        let hasNew = terminals.contains { tabNames[$0] == nil }
        guard !terminals.isEmpty, namesTask == nil, -namesAskedAt.timeIntervalSinceNow > (hasNew ? 10 : 30) else { return }
        namesAskedAt = .now
        namesTask = Task {
            let names = await Orca.tabNames()
            guard !Task.isCancelled else { return }
            namesTask = nil
            guard let names else { return }
            tabNames = names
            publish()
        }
    }

    private func update(_ found: [AgentSession]) {
        self.found = found
        // Forget dismissed sessions that have ended.
        let ids = Set(found.map(\.id))
        dismissed = dismissed.filter { ids.contains($0.key) }
        answered.formIntersection(found.compactMap(\.request?.id))
        publish()
    }

    /// Views redraw on every assignment, so only assign when something is different.
    private func publish() {
        let visible = found.filter { dismissed[$0.id] != $0.updatedAt }.map { session in
            var session = session
            session.title = session.terminal.flatMap { tabNames[$0] } ?? session.title
            if let request = session.request, answered.contains(request.id) {
                session.request = nil
                session.state = .working
            }
            return session
        }
        if visible != sessions { sessions = visible }
    }
}
