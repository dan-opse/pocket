import SwiftUI

/// A speaker button and a small slider for the Mac's own volume, so it works with every player.
struct VolumeControl: View {
    /// Made here rather than shared, so Pocket only listens while this control is on screen.
    @State private var volume = OutputVolume()
    /// Where the user is dragging to. Some outputs round the volume, which would make the slider jitter.
    @State private var draggedTo: Double?

    private var shownLevel: Double { draggedTo ?? (volume.isMuted ? 0 : volume.level ?? 0) }

    var body: some View {
        HStack(spacing: 4) {
            IconButton(label: volume.isSilent ? "Unmute" : "Mute", symbol: symbol, size: 11, opacity: 0.8, action: volume.toggleMute)
            slider
        }
        .disabled(volume.level == nil)
        .opacity(volume.level == nil ? 0.4 : 1)
        .help(volume.level == nil ? "This output has no volume the Mac can change. Use the controls on the device itself." : "")
        .onAppear { volume.start() }
        .onDisappear { volume.stop() }
    }

    private var slider: some View {
        ThinSlider(fraction: shownLevel) { level in
            draggedTo = level
            volume.setLevel(level)
        } onRelease: {
            draggedTo = nil
        }
        .frame(width: 76, height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume")
        .accessibilityValue(volume.level == nil ? "Not available" : shownLevel.formatted(.percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in
            volume.setLevel(min(max(shownLevel + (direction == .increment ? 0.1 : -0.1), 0), 1))
        }
    }

    private var symbol: String {
        if volume.level == nil || volume.isSilent { return "speaker.slash.fill" }
        return switch shownLevel {
        case ..<0.34: "speaker.wave.1.fill"
        case ..<0.67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }
}
