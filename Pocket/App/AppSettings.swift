import Foundation

/// The user's choices. Each one is saved the moment it changes.
@Observable
final class AppSettings {
    var showMusic: Bool { didSet { store.set(showMusic, forKey: "showMusic") } }
    var showAgents: Bool { didSet { store.set(showAgents, forKey: "showAgents") } }
    /// Off means the bars still move, but Pocket never listens.
    var liveWaveform: Bool { didSet { store.set(liveWaveform, forKey: "liveWaveform") } }
    /// Open the notch by itself when an agent needs you.
    var openForAlerts: Bool { didSet { store.set(openForAlerts, forKey: "openForAlerts") } }

    private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: ["showMusic": true, "showAgents": true, "liveWaveform": false, "openForAlerts": true])
        showMusic = store.bool(forKey: "showMusic")
        showAgents = store.bool(forKey: "showAgents")
        liveWaveform = store.bool(forKey: "liveWaveform")
        openForAlerts = store.bool(forKey: "openForAlerts")
    }
}
