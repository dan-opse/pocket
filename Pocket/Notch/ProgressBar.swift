import SwiftUI

/// Shows how far into the song we are. Drag or click it to jump.
struct ProgressBar: View {
    let track: Track
    let seek: (TimeInterval) -> Void

    /// Where the user is dragging to. While set, it replaces the real position.
    @State private var draggedTo: TimeInterval?

    var body: some View {
        Group {
            if track.isPlaying {
                // Twice a second is enough: the bar moves less than a point each time.
                TimelineView(.periodic(from: track.measuredAt, by: 0.5)) { row(at: $0.date) }
            } else {
                row(at: .now)
            }
        }
        .frame(height: 16)
        .disabled(track.duration <= 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue(Self.clock(track.position(at: .now)))
        .accessibilityAdjustableAction { direction in
            seek(track.clamped(track.position(at: .now) + (direction == .increment ? 10 : -10)))
        }
    }

    private func row(at date: Date) -> some View {
        let position = draggedTo ?? track.position(at: date)
        return HStack(spacing: 8) {
            Text(Self.clock(position))
                .frame(minWidth: 32, alignment: .leading)
            ThinSlider(fraction: track.duration > 0 ? position / track.duration : 0) { fraction in
                draggedTo = track.duration * fraction
            } onRelease: {
                // Only jump when the drag ends, so the player is not flooded with requests.
                draggedTo.map(seek)
                draggedTo = nil
            }
            Text(track.duration > 0 ? "-" + Self.clock(track.duration - position) : "--:--")
                .frame(minWidth: 32, alignment: .trailing)
        }
        .font(.system(size: 10, weight: .medium).monospacedDigit())
        .foregroundStyle(.white.opacity(0.5))
    }

    private static func clock(_ time: TimeInterval) -> String {
        let format: Duration.TimeFormatStyle.Pattern = time >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(Int(time)).formatted(.time(pattern: format))
    }
}

private extension Track {
    func clamped(_ position: TimeInterval) -> TimeInterval { min(max(position, 0), max(duration, 0)) }
}
