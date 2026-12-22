import SwiftUI

/// One agent: whether Pocket's hook is in place, with a button to add or remove it.
struct AgentHookRow: View {
    let kind: AgentKind
    let installer: HookInstaller

    /// Read from disk after the row appears, never while drawing it.
    @State private var status: HookStatus?
    @State private var failure: String?

    var body: some View {
        LabeledContent {
            button
        } label: {
            Text(kind.name)
            Text(statusText)
            ErrorNote(message: failure)
        }
        .onAppear(perform: refresh)
        // The tool's settings may have changed while Pocket was in the background.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private var statusText: String {
        switch status {
        case nil: "Checking…"
        case .agentMissing: "Not installed on this Mac"
        case .notInstalled: "Hook not installed"
        case .installed: "Hook installed"
        case .unsupported: "Shows open or closed only"
        case .error(let message): message
        }
    }

    @ViewBuilder private var button: some View {
        switch status {
        case .notInstalled:
            Button("Install") { change(installer.install) }
                .accessibilityLabel("Install hook for \(kind.name)")
        case .installed:
            Button("Remove") { change(installer.remove) }
                .accessibilityLabel("Remove hook for \(kind.name)")
        default:
            EmptyView()
        }
    }

    private func change(_ action: (AgentKind) throws -> Void) {
        failure = nil
        do {
            try action(kind)
        } catch {
            failure = error.localizedDescription
        }
        refresh()
    }

    private func refresh() {
        status = installer.status(of: kind)
    }
}
