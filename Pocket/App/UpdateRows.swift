import SwiftUI

/// The current version, a button to look for a newer one, and the switch for automatic checks.
struct UpdateRows: View {
    @Bindable var updater: AppUpdater

    var body: some View {
        // Not a LabeledContent: that would make "Pocket 0.2.0" the button's name in VoiceOver.
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Pocket \(updater.version)")
                Text(status)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(updater.found == nil ? "Check for Updates" : "Update…", action: updater.check)
                .disabled(!updater.canCheck)
        }
        Toggle(isOn: $updater.checksAutomatically) {
            Text("Automatically check for updates")
            Text("Looks once a day on GitHub. Pocket asks before it installs anything.")
        }
        .disabled(!updater.isRunning)
        if let blocked = updater.blocked {
            Label(blocked, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        ErrorNote(message: updater.failure)
    }

    private var status: String {
        if let found = updater.found { return "Pocket \(found) is available" }
        if updater.lastCheckFailed { return "The last check didn't finish" }
        guard let date = updater.lastChecked else { return "Not checked for updates yet" }
        let time = date.formatted(.dateTime.hour().minute())
        if Calendar.current.isDateInToday(date) { return "Last checked today at \(time)" }
        return "Last checked \(date.formatted(date: .abbreviated, time: .omitted)) at \(time)"
    }
}
