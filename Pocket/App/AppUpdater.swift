import Foundation
import Sparkle

/// Looks for new versions of Pocket and installs them, using Sparkle.
/// The feed address, the public key and the defaults are in Pocket-Info.plist.
@Observable
final class AppUpdater: NSObject {
    /// For example "0.2.0".
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    /// Why Pocket can't replace itself from where it is now. Nil when it can.
    let blocked = AppUpdater.reasonBlocked(at: Bundle.main.bundleURL)

    private(set) var isRunning = false
    private(set) var canCheck = false
    private(set) var lastChecked: Date?
    /// The last check ended without reading the list of versions, such as when offline.
    private(set) var lastCheckFailed = false
    private(set) var failure: String?
    /// A newer version that an automatic check found and you have not looked at yet.
    private(set) var found: String?

    /// Sparkle saves this choice itself, so there is no copy of it in `AppSettings`.
    var checksAutomatically = false {
        didSet {
            guard let sparkle, checksAutomatically != oldValue else { return }
            sparkle.automaticallyChecksForUpdates = checksAutomatically
        }
    }

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var hasReadFeed = false
    @ObservationIgnored private var canCheckObserver: NSKeyValueObservation?
    private var sparkle: SPUUpdater? { controller?.updater }

    /// Makes no network request unless automatic checks are on and one is due.
    func start() {
        guard controller == nil, blocked == nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        let sparkle = controller.updater
        do {
            try sparkle.start()
        } catch {
            failure = "Updates are not working: \(error.localizedDescription)"
            return
        }
        checksAutomatically = sparkle.automaticallyChecksForUpdates
        lastChecked = sparkle.lastUpdateCheckDate
        self.controller = controller
        isRunning = true
        canCheckObserver = sparkle.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] sparkle, _ in
            // Sparkle changes this on the main thread only.
            MainActor.assumeIsolated { self?.canCheck = sparkle.canCheckForUpdates }
        }
    }

    /// Sparkle shows the result, and asks before it installs anything.
    func check() {
        found = nil
        sparkle?.checkForUpdates()
    }

    /// macOS runs a downloaded app from a temporary read-only copy until it is moved in Finder.
    /// An app opened straight from its disk image can't be replaced either.
    static func reasonBlocked(at app: URL) -> String? {
        let isTemporary = app.path.contains("/AppTranslocation/")
        let isReadOnly = (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
        guard isTemporary || isReadOnly else { return nil }
        return "Pocket can't update itself because it is running from the disk image or a temporary read-only copy. Quit Pocket, drag it to the Applications folder in Finder, then open it from there."
    }
}

extension AppUpdater: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        lastCheckFailed = !hasReadFeed
        // Sparkle also moves its date on when a check fails.
        if hasReadFeed { lastChecked = updater.lastUpdateCheckDate }
        hasReadFeed = false
    }

    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        hasReadFeed = true
    }
}

/// Pocket sits in the background, so an update found by an automatic check waits in
/// Settings and the menu bar menu. No window opens over your work.
extension AppUpdater: SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        found = handleShowingUpdate ? nil : update.displayVersionString
    }
}
