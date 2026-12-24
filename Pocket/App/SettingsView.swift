import SwiftUI

/// The Settings window, laid out like System Settings: pages on the left, the chosen one on the right.
struct SettingsView: View {
    let services: Services
    /// Previews pass one that points at a temporary folder.
    var installer = HookInstaller()
    @State var page = SettingsPage.general

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: Binding { page } set: { page = $0 ?? page }) { page in
                Label {
                    Text(page.title)
                } icon: {
                    SettingsIcon(page: page, size: 20)
                }
            }
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 280)
        } detail: {
            Form {
                Section { SettingsHeader(page: page).faintScroller() }
                content
            }
            .formStyle(.grouped)
            // A new form for each page, so each one starts at the top.
            .id(page)
            .navigationTitle(page.title)
            .frame(minWidth: 400)
        }
        .frame(minHeight: 360)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .general: GeneralSettings(services: services)
        case .music: MusicSettings(services: services)
        case .agents: AgentSettings(settings: services.settings, installer: installer)
        }
    }
}

private struct GeneralSettings: View {
    let services: Services

    var body: some View {
        @Bindable var settings = services.settings

        Section {
            ScreenPicker(settings: settings)
            Picker("Notch theme", selection: $settings.theme) {
                ForEach(NotchTheme.allCases) { Text($0.title).tag($0) }
            }
        }
        Section { LoginItemRow() }
        Section("Updates") { UpdateRows(updater: services.updater) }
    }
}

private struct MusicSettings: View {
    let services: Services

    var body: some View {
        @Bindable var settings = services.settings

        Section { Toggle("Show Music in the notch", isOn: $settings.showMusic) }
        Section {
            Toggle(isOn: $settings.liveWaveform) {
                Text("Live waveform")
                Text("macOS asks for audio recording permission the first time it listens to music that is playing. Nothing is recorded.")
            }
            .disabled(!settings.showMusic)
            ErrorNote(message: services.nowPlaying.errorMessage)
            ErrorNote(message: services.audio.errorMessage)
        }
    }
}

private struct AgentSettings: View {
    @Bindable var settings: AppSettings
    let installer: HookInstaller
    @State private var hookChanges = 0

    var body: some View {
        Section { Toggle("Show Agents in the notch", isOn: $settings.showAgents) }
        Section("Alerts") {
            Toggle("Open the notch when an agent needs you", isOn: $settings.openForAlerts)
            Toggle("Keep it open until I deal with it", isOn: $settings.keepAlertsOpen)
                .disabled(!settings.openForAlerts)
            Toggle("Play a sound when an agent needs you", isOn: $settings.soundForAlerts)
        }
        .disabled(!settings.showAgents)
        Section {
            ForEach(AgentKind.allCases) { kind in
                AgentHookRow(kind: kind, installer: installer, changes: $hookChanges)
            }
        } header: {
            Text("Hooks")
        } footer: {
            Text("Install adds Pocket's hooks to that tool, backing up any settings file it changes, which may be re-indented. Remove takes the hooks out. With Claude's hook you can also answer its questions from the notch.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A red line of text, shown only when something has gone wrong.
struct ErrorNote: View {
    let message: String?

    var body: some View {
        if let message {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.red)
        }
    }
}

#Preview {
    // A separate suite and an empty home folder, so the preview can't touch real settings.
    let store = UserDefaults(suiteName: "PocketPreview")!
    SettingsView(
        services: Services(settings: AppSettings(store: store)),
        installer: HookInstaller(home: .temporaryDirectory.appending(path: "PocketPreview"))
    )
}
