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
    /// Claude Code's own list of open sessions. A file appears there when one starts.
    @ObservationIgnored private let claudeSessions: URL
    @ObservationIgnored private var watchers: [FolderWatcher] = []
    @ObservationIgnored private var exitWatchers: [pid_t: ExitWatcher] = [:]
    /// Asks for another look. Nil while stopped.
    @ObservationIgnored private var lookSoon: (@Sendable () -> Void)?
    /// True while the Agents page is on screen, which is when names matter.
    @ObservationIgnored var isShown = false {
        didSet { if isShown, !oldValue { refreshTabNames(ifOlderThan: 5) } }
    }
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    /// Everything found last time, including what the user dismissed.
    @ObservationIgnored private var found: [AgentSession] = []
    /// Session id, and when that session had last changed at the time it was dismissed.
    @ObservationIgnored private var dismissed: [String: Date] = [:]
    /// Requests answered here, hidden until the hook has passed the answer on.
    @ObservationIgnored private var answered: Set<AgentRequest.ID> = []
    /// Orca's tab names by terminal, the terminals it has been asked about, and when.
    @ObservationIgnored private var tabNames: [String: String] = [:]
    @ObservationIgnored private var namedTerminals: Set<String> = []
    @ObservationIgnored private var namesAskedAt = Date.distantPast
    @ObservationIgnored private var namesTask: Task<Void, Never>?

    /// Tests pass a temporary home folder here.
    init(sessions: [AgentSession] = [], home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.sessions = sessions
        installer = HookInstaller(home: home)
        folder = home.appending(path: ".pocket/sessions")
        requests = home.appending(path: ".pocket/requests")
        openMarker = home.appending(path: ".pocket/answering")
        claudeSessions = home.appending(path: ".claude/sessions")
    }

    func start() {
        guard tasks.isEmpty else { return }
        installer.updateInstalledFiles()
        makePrivate([folder.deletingLastPathComponent(), folder, requests])
        try? "\(getpid())\n".write(to: openMarker, atomically: true, encoding: .utf8)

        // Every reason to look goes through one queue. Extra ones that arrive during a look become a single next look.
        let (looks, queue) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let lookSoon: @Sendable () -> Void = { queue.yield() }
        self.lookSoon = lookSoon
        watchers = [folder, requests, claudeSessions].compactMap { FolderWatcher($0, onChange: lookSoon) }
        // Changes above and agents quitting are heard at once. This finds the rest, such as
        // an agent without a hook starting. The tolerance lets macOS wake us along with others.
        let nowAndThen = Task {
            while !Task.isCancelled {
                queue.yield()
                try? await Task.sleep(for: .seconds(4), tolerance: .seconds(1))
            }
        }
        let looking = Task { [weak self, folder, requests] in
            var known: [pid_t: AgentProcess.Facts] = [:]
            for await _ in looks {
                let (found, facts) = await Self.look(in: folder, requests: requests, known: known)
                guard !Task.isCancelled else { return }
                known = facts
                self?.update(found)
                self?.refreshTabNames(ifOlderThan: 30)
                // Busy agents write many notes. This looks at most a few times a second.
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        tasks = [nowAndThen, looking]
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
        watchers = []
        exitWatchers = [:]
        lookSoon = nil
        namedTerminals = []
        namesTask?.cancel()
        namesTask = nil
        namesAskedAt = .distantPast
        try? FileManager.default.removeItem(at: openMarker)
        // Otherwise an alert you have since answered would show again at the next start.
        found = []
        sessions = []
    }

    /// These hold what agents ask and where you work. Folders that were already there may be open to others.
    private func makePrivate(_ folders: [URL]) {
        let files = FileManager.default
        for folder in folders {
            try? files.createDirectory(at: folder, withIntermediateDirectories: true)
            try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        }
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
        // Checked first, as looking at the prompt may type a space, and again after, as it takes a moment.
        try requireResting(session, in: terminal)
        try await Orca.requireEmptyPrompt(terminal, mayShowSuggestion: session.kind == .claude)
        try requireResting(session, in: terminal)
        try await Orca.type(message, into: terminal)
    }

    /// The session given may be out of date by now, so this looks up its latest state.
    private func requireResting(_ session: AgentSession, in terminal: String) throws {
        guard let latest = found.first(where: { $0.id == session.id }), latest.pid == session.pid,
              latest.terminal == terminal
        else { throw SendError.gone }
        try Self.requireInFront(latest)
        guard Self.isResting(latest), latest.state != .needsApproval else {
            throw AgentError.busy
        }
    }

    /// Text typed for an agent that has quit or is paused would reach the shell, which would run it.
    static func requireInFront(_ session: AgentSession) throws {
        guard let now = ProcessList.entry(for: session.pid), now.startedAt == session.startedAt else { throw SendError.gone }
        guard !now.isStopped, now.isInFront else { throw SendError.notInFront }
    }

    private static func isResting(_ session: AgentSession) -> Bool {
        if session.kind == .claude { return ClaudeSessionFile.read(pid: session.pid)?.status == "idle" }
        return [.idle, .done].contains(session.state)
    }

    // MARK: Looking

    /// Runs away from the main thread, so the notch never stutters.
    @concurrent private static func look(
        in folder: URL, requests: URL, known: [pid_t: AgentProcess.Facts]
    ) async -> ([AgentSession], [pid_t: AgentProcess.Facts]) {
        // Notes first: a program that starts in between is then listed as open, never missed.
        let notes = SessionNote.readAll(in: folder)
        let open = AgentRequest.readAll(in: requests)
        var known = known
        let processes = AgentProcess.all(known: &known)
        let byPid = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let sessions = SessionMerger.merge(notes: notes, processes: processes, now: .now).map { session in
            var session = session
            // A background service has no terminal of its own, whatever its environment says.
            session.terminal = byPid[session.pid]?.terminal
            session.startedAt = byPid[session.pid]?.startedAt
            if session.kind == .claude { session.title = ClaudeSessionFile.read(pid: session.pid)?.name }
            if session.state == .needsApproval { session.request = open.first { $0.sessionID == session.id } }
            return session
        }
        return (sessions, known)
    }

    /// Asking Orca costs far more than a look, so it happens only for a new tab,
    /// or now and then while the names are on screen.
    private func refreshTabNames(ifOlderThan age: TimeInterval) {
        let terminals = Set(found.compactMap(\.terminal))
        let hasNew = !terminals.isSubset(of: namedTerminals)
        guard !terminals.isEmpty, namesTask == nil, hasNew || isShown,
              -namesAskedAt.timeIntervalSinceNow > (hasNew ? 10 : age) else { return }
        namesAskedAt = .now
        namesTask = Task {
            let names = await Orca.tabNames()
            guard !Task.isCancelled else { return }
            namesTask = nil
            guard let names else { return }
            tabNames = names
            namedTerminals = terminals
            publish()
        }
    }

    private func update(_ found: [AgentSession]) {
        self.found = found
        // Forget dismissed sessions that have ended.
        let ids = Set(found.map(\.id))
        dismissed = dismissed.filter { ids.contains($0.key) }
        answered.formIntersection(found.compactMap(\.request?.id))
        watchExits(of: Set(found.map(\.pid)))
        publish()
    }

    /// So a closed agent leaves the list at once.
    private func watchExits(of pids: Set<pid_t>) {
        guard let lookSoon else { return }
        exitWatchers = Dictionary(uniqueKeysWithValues: pids.filter { $0 > 0 }.map { pid in
            (pid, exitWatchers[pid] ?? ExitWatcher(pid, onExit: lookSoon))
        })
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
