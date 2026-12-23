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

    /// Play a short ping when an agent needs you.
    var soundForAlerts: Bool { didSet { store.set(soundForAlerts, forKey: "soundForAlerts") } }

    /// On: an alert stays open until you deal with it. Off: it closes after a few seconds.
    var keepAlertsOpen: Bool { didSet { store.set(keepAlertsOpen, forKey: "keepAlertsOpen") } }

    /// The display the notch is on. Nil lets Pocket pick.
    /// The name is saved too, so Settings can still show it while the display is unplugged.
    var screen: ScreenChoice? {
        didSet {
            store.set(screen?.id, forKey: "screenID")
            store.set(screen?.name, forKey: "screenName")
        }
    }

    private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: [
            "showMusic": true, "showAgents": true, "liveWaveform": false,
            "openForAlerts": true, "keepAlertsOpen": true, "soundForAlerts": true,
        ])
        showMusic = store.bool(forKey: "showMusic")
        showAgents = store.bool(forKey: "showAgents")
        liveWaveform = store.bool(forKey: "liveWaveform")
        openForAlerts = store.bool(forKey: "openForAlerts")
        keepAlertsOpen = store.bool(forKey: "keepAlertsOpen")
        soundForAlerts = store.bool(forKey: "soundForAlerts")
        screen = store.string(forKey: "screenID").map {
            ScreenChoice(id: $0, name: store.string(forKey: "screenName") ?? "Chosen display")
        }
    }
}
