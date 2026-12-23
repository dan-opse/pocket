import SwiftUI

/// Chooses the display the notch appears on.
struct ScreenPicker: View {
    @Bindable var settings: AppSettings
    @State private var connected = ScreenChoice.connected()

    var body: some View {
        Picker(selection: selection) {
            Text("Automatic").tag(String?.none)
            Divider()
            ForEach(connected) { Text($0.name).tag(Optional($0.id)) }
            if let missing {
                Text("\(missing.name) (not connected)").tag(Optional(missing.id))
            }
        } label: {
            Text("Show Pocket on")
            Text(explanation)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            connected = ScreenChoice.connected()
        }
    }

    private var selection: Binding<String?> {
        Binding {
            settings.screen?.id
        } set: { id in
            // Picking the unplugged display again changes nothing.
            guard id != settings.screen?.id else { return }
            settings.screen = connected.first { $0.id == id }
        }
    }

    /// The chosen display, when it is unplugged.
    private var missing: ScreenChoice? {
        settings.screen.flatMap { screen in connected.contains { $0.id == screen.id } ? nil : screen }
    }

    private var explanation: String {
        if missing != nil { return "Pocket moves back when this display is connected again." }
        return settings.screen == nil
            ? "Uses the display with a notch, or your main display if there is none."
            : "If this display is disconnected, Pocket moves to another one."
    }
}
