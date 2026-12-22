// Adapted from Isle (MIT, (c) 2026 Matthew Hamilton). See Vendor/isle-LICENSE.txt
import SwiftUI

/// Six bars that move with the music. They follow the real sound when Pocket is listening,
/// make up a gentle movement when it is not, and shrink to dots when paused.
struct WaveformView: View {
    let nowPlaying: NowPlayingService
    let audio: AudioLevels
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isPlaying = nowPlaying.track?.isPlaying ?? false
        let inventsMovement = isPlaying && audio.levels.isEmpty && !reduceMotion

        // Pausing the timeline is what keeps the CPU idle when nothing plays.
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !inventsMovement)) { context in
            WaveformBars(levels: levels(at: context.date), strength: isPlaying ? 1 : 0)
                .fill(LinearGradient(colors: nowPlaying.colors, startPoint: .leading, endPoint: .trailing))
        }
        .animation(.easeOut(duration: 0.3), value: isPlaying)
        .accessibilityHidden(true)
    }

    private func levels(at date: Date) -> [Double] {
        if reduceMotion { return [0.35, 0.7, 0.5, 0.9, 0.6, 0.4] }
        return audio.levels.isEmpty ? Self.inventedLevels(at: date) : audio.levels
    }

    /// Each bar swings at its own speed. Even speeds would look like a wave marching past.
    private static func inventedLevels(at date: Date) -> [Double] {
        let time = date.timeIntervalSinceReferenceDate
        return zip([4.6, 6.3, 3.8, 7.4, 5.2, 3.3], [0, 0.9, 1.8, 0.45, 2.3, 1.35]).map { speed, start in
            0.55 + 0.35 * sin(time * speed + start)
        }
    }
}

/// The bars as one shape, so a single gradient runs across all of them.
private struct WaveformBars: Shape {
    let levels: [Double]
    /// 1 shows the levels, 0 shows dots. Animating it opens and closes the bars smoothly.
    var strength: Double

    var animatableData: Double {
        get { strength }
        set { strength = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let spacing: CGFloat = 2
        let barWidth = (rect.width - spacing * CGFloat(levels.count - 1)) / CGFloat(levels.count)
        var path = Path()
        for (index, level) in levels.enumerated() {
            let height = max(barWidth, rect.height * level * strength)
            let bar = CGRect(
                x: rect.minX + CGFloat(index) * (barWidth + spacing), y: rect.midY - height / 2,
                width: barWidth, height: height
            )
            path.addRoundedRect(in: bar, cornerSize: CGSize(width: barWidth / 2, height: barWidth / 2))
        }
        return path
    }
}
