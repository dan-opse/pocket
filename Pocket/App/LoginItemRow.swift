import ServiceManagement
import SwiftUI

/// The launch at login switch. macOS stores this choice, not Pocket, so we always ask it.
struct LoginItemRow: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failure: String?

    var body: some View {
        Toggle("Launch at login", isOn: Binding(get: { isOn }, set: setOn))
            // The user may have changed it in System Settings while we were in the background.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                refresh()
            }
            .onAppear(perform: refresh)

        if status == .requiresApproval {
            LabeledContent("macOS needs you to allow this.") {
                Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
            }
        }
        ErrorNote(message: failure)
    }

    /// Waiting for approval still counts as on, so it can be switched off again.
    private var isOn: Bool { status == .enabled || status == .requiresApproval }

    private func setOn(_ on: Bool) {
        failure = nil
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            failure = "Could not change launch at login: \(error.localizedDescription)"
        }
        refresh()
    }

    private func refresh() {
        status = SMAppService.mainApp.status
    }
}
