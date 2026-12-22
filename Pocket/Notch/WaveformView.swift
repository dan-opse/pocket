// Adapted from Isle (MIT, (c) 2026 Matthew Hamilton). See Vendor/isle-LICENSE.txt
import SwiftUI

/// Six bars that move with the music. They follow the real sound when Pocket is listening,
/// make up a gentle movement when it is not, and shrink to dots when paused.
struct WaveformView: View {
    let nowPlaying: NowPlayingService
    let audio: AudioLevels
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        WaveformBars(movement: movement, colors: nowPlaying.colors)
            .accessibilityHidden(true)
    }

    private var movement: WaveformMovement {
        guard nowPlaying.track?.isPlaying == true else { return .dots }
        if reduceMotion { return .levels([0.35, 0.7, 0.5, 0.9, 0.6, 0.4]) }
        return audio.levels.isEmpty ? .swinging : .levels(audio.levels)
    }
}

/// What the bars are doing.
enum WaveformMovement: Equatable {
    case dots
    /// The made-up movement.
    case swinging
    /// One height per bar, from 0 to 1.
    case levels([Double])
}

/// Puts the AppKit view below into SwiftUI.
/// SwiftUI would have to redraw every frame itself. AppKit's layers can be animated by macOS instead.
private struct WaveformBars: NSViewRepresentable {
    let movement: WaveformMovement
    let colors: [Color]

    func makeNSView(context: Context) -> WaveformBarsView { WaveformBarsView() }

    func updateNSView(_ view: WaveformBarsView, context: Context) {
        view.colors = colors
        view.movement = movement
    }
}
