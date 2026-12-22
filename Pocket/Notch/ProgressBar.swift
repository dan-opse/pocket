import SwiftUI

/// Shows how far into the song we are. Drag or click it to jump.
struct ProgressBar: View {
    let track: Track
    let seek: (TimeInterval) -> Void

    /// Where the user is dragging to. While set, it replaces the real position.
    @State private var draggedTo: TimeInterval?
    @State private var isHovered = false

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
            bar(fraction: track.duration > 0 ? position / track.duration : 0)
            Text(track.duration > 0 ? "-" + Self.clock(track.duration - position) : "--:--")
                .frame(minWidth: 32, alignment: .trailing)
        }
        .font(.system(size: 10, weight: .medium).monospacedDigit())
        .foregroundStyle(.white.opacity(0.5))
    }

    private func bar(fraction: Double) -> some View {
        GeometryReader { box in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Rectangle().fill(.white.opacity(0.9))
                    .frame(width: box.size.width * fraction)
            }
            .clipShape(.capsule)
            .frame(height: isHovered || draggedTo != nil ? 7 : 5)
            // The bar is thin, but the whole row height can be grabbed.
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(drag(width: box.size.width))
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
    }

    /// Only jumps when the drag ends, so the player is not flooded with requests.
    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { draggedTo = track.clamped(track.duration * $0.location.x / width) }
            .onEnded { _ in
                draggedTo.map(seek)
                draggedTo = nil
            }
    }

    private static func clock(_ time: TimeInterval) -> String {
        let format: Duration.TimeFormatStyle.Pattern = time >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(Int(time)).formatted(.time(pattern: format))
    }
}

private extension Track {
    func clamped(_ position: TimeInterval) -> TimeInterval { min(max(position, 0), max(duration, 0)) }
}
