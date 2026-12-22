import Foundation

/// Watches every agent on this Mac, from the notes their hooks write and from the programs running.
@Observable
final class AgentMonitor {
    /// Most urgent first.
    private(set) var sessions: [AgentSession]

    @ObservationIgnored private let installer: HookInstaller
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    /// Everything found last time, including what the user dismissed.
    @ObservationIgnored private var found: [AgentSession] = []
    /// Session id, and when that session had last changed at the time it was dismissed.
    @ObservationIgnored private var dismissed: [String: Date] = [:]

    /// Tests pass a temporary home folder here.
    init(sessions: [AgentSession] = [], home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.sessions = sessions
        installer = HookInstaller(home: home)
        folder = home.appending(path: ".pocket/sessions")
    }

    func start() {
        guard tasks.isEmpty else { return }
        installer.updateInstalledFiles()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        // Both reasons to look go through one queue. Extra ones that arrive during a look become a single next look.
        let (looks, queue) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        watcher = FolderWatcher(folder) { queue.yield() }
        let everyFewSeconds = Task {
            while !Task.isCancelled {
                queue.yield()
                try? await Task.sleep(for: .seconds(3))
            }
        }
        let looking = Task { [weak self, folder] in
            for await _ in looks {
                let found = await Self.look(in: folder)
                guard !Task.isCancelled else { return }
                self?.update(found)
            }
        }
        tasks = [everyFewSeconds, looking]
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
        watcher = nil
        // Otherwise an alert you have since answered would show again at the next start.
        found = []
        sessions = []
    }

    /// Hides a finished or waiting session until it changes again.
    func dismiss(_ session: AgentSession) {
        dismissed[session.id] = session.updatedAt
        publish()
    }

    /// Runs away from the main thread, so the notch never stutters.
    @concurrent private static func look(in folder: URL) async -> [AgentSession] {
        // Notes first: a program that starts in between is then listed as open, never missed.
        let notes = SessionNote.readAll(in: folder)
        return SessionMerger.merge(notes: notes, processes: AgentProcess.all(), now: .now)
    }

    private func update(_ found: [AgentSession]) {
        self.found = found
        // Forget dismissed sessions that have ended.
        let ids = Set(found.map(\.id))
        dismissed = dismissed.filter { ids.contains($0.key) }
        publish()
    }

    /// Views redraw on every assignment, so only assign when something is different.
    private func publish() {
        let visible = found.filter { dismissed[$0.id] != $0.updatedAt }
        if visible != sessions { sessions = visible }
    }
}
