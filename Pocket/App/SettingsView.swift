import SwiftUI

/// The Settings window: general choices, music, then one row per agent.
struct SettingsView: View {
    let services: Services
    /// Previews pass one that points at a temporary folder.
    var installer = HookInstaller()

    var body: some View {
        @Bindable var settings = services.settings

        Form {
            Section("General") {
                Toggle("Show Music", isOn: $settings.showMusic)
                Toggle("Show Agents", isOn: $settings.showAgents)
                Toggle("Open the notch when an agent needs you", isOn: $settings.openForAlerts)
                Toggle("Keep it open until I deal with it", isOn: $settings.keepAlertsOpen)
                    .disabled(!settings.openForAlerts)
                LoginItemRow()
            }

            Section("Music") {
                Toggle(isOn: $settings.liveWaveform) {
                    Text("Live waveform")
                    Text("macOS asks for audio recording permission the first time it listens to music that is playing. Nothing is recorded.")
                }
                ErrorNote(message: services.nowPlaying.errorMessage)
                ErrorNote(message: services.audio.errorMessage)
            }

            Section("Agents") {
                Text("Install adds Pocket's hooks to that tool, backing up any settings file it changes, which may be re-indented. Remove takes the hooks out. With Claude's hook you can also answer its questions from the notch.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                ForEach(AgentKind.allCases) { kind in
                    AgentHookRow(kind: kind, installer: installer)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 740)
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
