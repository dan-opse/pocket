import SwiftUI

@main struct PocketApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("Pocket", systemImage: "tray.fill") {
            if let version = delegate.updater.found {
                Button("Update to Pocket \(version)…", action: delegate.updater.check)
            }
            Button("Settings…") { delegate.showSettings() }
                .keyboardShortcut(",")
            Divider()
            Button("Quit Pocket") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let services = Services()
    private lazy var notch = NotchWindowController(services: services)
    private var settingsWindow: NSWindow?
    var updater: AppUpdater { services.updater }

    func applicationDidFinishLaunching(_ notification: Notification) {
        notch.start()
        updater.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        notch.stop()
    }

    func showSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindow(content: SettingsView(services: services))
        }
        // Pocket has no Dock icon, so it has to ask to come to the front.
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
