import SwiftUI

/// One agent: whether Pocket's hook is in place, with a button to add or remove it.
struct AgentHookRow: View {
    let kind: AgentKind
    let installer: HookInstaller
    /// Goes up after every change. The rows share one script, so a change to one can fix another.
    @Binding var changes: Int

    /// Read from disk after the row appears, never while drawing it.
    @State private var status: HookStatus?
    @State private var failure: String?

    var body: some View {
        LabeledContent {
            button
        } label: {
            Text(kind.name)
            Text(statusText)
            if status == .installed { Text(nextStep) }
            ErrorNote(message: failure)
        }
        .onAppear(perform: refresh)
        .onChange(of: changes) { refresh() }
        // The tool's settings may have changed while Pocket was in the background.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private var statusText: String {
        switch status {
        case nil: "Checking…"
        case .agentMissing: "Not found on this Mac"
        case .notInstalled: "Hook not installed"
        case .installed: "Hook installed"
        case .incomplete: "Part of the hook is missing or was changed"
        case .error(let message): message
        }
    }

    /// Tools only read their hooks when they start.
    private var nextStep: String {
        switch kind {
        case .codex: "Restart open sessions, then type /hooks in Codex and trust Pocket's hooks."
        case .cursor: "Restart Cursor. If your cursor-agent command is really Grok, install Grok's hook too."
        default: "Restart open sessions to start seeing their status."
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
        case .incomplete:
            HStack {
                Button("Remove") { change(installer.remove) }
                    .accessibilityLabel("Remove hook for \(kind.name)")
                Button("Repair") { change(installer.install) }
                    .accessibilityLabel("Repair hook for \(kind.name)")
            }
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
        changes += 1
    }

    private func refresh() {
        status = installer.status(of: kind)
    }
}
