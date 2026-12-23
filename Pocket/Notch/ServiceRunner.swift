import AppKit

/// Whether Reduce Motion is on in System Settings. The waveform doesn't move then.
@Observable
private final class MotionPreference {
    private(set) var isReduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.isReduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        }
    }

    isolated deinit { observer.map(NSWorkspace.shared.notificationCenter.removeObserver) }
}

/// Keeps the services running, or not, to match the settings. Changes apply at once.
final class ServiceRunner {
    private let services: Services
    private let motion = MotionPreference()
    private var tasks: [Task<Void, Never>] = []
    private var musicIsRunning = false
    private var agentsAreRunning = false

    init(services: Services) { self.services = services }

    func start() {
        tasks = [Task { await followSettings() }, Task { await followPlayer() }]
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
        services.audio.stop()
        setMusic(running: false)
        setAgents(running: false)
    }

    /// `Observations` waits quietly and gives a new value each time something it read changes.
    private func followSettings() async {
        let settings = services.settings
        for await (music, agents) in Observations({ (settings.showMusic, settings.showAgents) }) {
            if Task.isCancelled { return }
            setMusic(running: music)
            setAgents(running: agents)
        }
    }

    private func setMusic(running: Bool) {
        guard running != musicIsRunning else { return }
        musicIsRunning = running
        running ? services.nowPlaying.start() : services.nowPlaying.stop()
    }

    private func setAgents(running: Bool) {
        guard running != agentsAreRunning else { return }
        agentsAreRunning = running
        running ? services.agents.start() : services.agents.stop()
    }

    /// Listens to the player only while the live waveform is wanted and something is playing.
    private func followPlayer() async {
        let services = services, motion = motion
        for await player in Observations({ motion.isReduced ? nil : Self.playerToHear(services) }) {
            if Task.isCancelled { return }
            if let player {
                services.audio.follow(appBundleID: player.bundleID, pid: player.pid)
            } else {
                services.audio.stop()
            }
        }
    }

    private static func playerToHear(_ services: Services) -> (bundleID: String, pid: pid_t?)? {
        guard services.settings.showMusic, services.settings.liveWaveform,
              let track = services.nowPlaying.track, track.isPlaying
        else { return nil }
        return (track.appBundleID, track.appPID)
    }
}
