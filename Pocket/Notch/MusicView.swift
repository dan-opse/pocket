import SwiftUI

/// The Music page: cover, title and artist, progress and playback buttons.
struct MusicView: View {
    static let height: CGFloat = 118

    let track: Track?
    let nowPlaying: NowPlayingService
    let audio: AudioLevels

    var body: some View {
        Group {
            if let track {
                player(track)
            } else {
                EmptyPage(
                    symbol: "music.note", title: "Nothing playing",
                    hint: nowPlaying.errorMessage ?? "Play a song and it will show up here."
                )
            }
        }
        .frame(height: Self.height)
    }

    private func player(_ track: Track) -> some View {
        HStack(spacing: 18) {
            CoverView(artwork: nowPlaying.artwork, size: 94, cornerRadius: 12)
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    VStack(spacing: 2) {
                        MarqueeText(text: track.title, font: .system(size: 14, weight: .semibold))
                        MarqueeText(text: track.artist, font: .system(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    WaveformView(nowPlaying: nowPlaying, audio: audio)
                        .frame(width: 30, height: 22)
                }
                ProgressBar(track: track, seek: nowPlaying.seek)
                    // A new bar for each song, so a drag begun in the last one can't jump in this one.
                    .id([track.title, track.artist, track.appBundleID, "\(track.duration)"])
                    .padding(.top, 6)
                controls(track)
                    .padding(.top, 2)
            }
        }
        .padding(.bottom, 8)
    }

    private func controls(_ track: Track) -> some View {
        HStack(spacing: 14) {
            IconButton(label: "Shuffle", symbol: "shuffle", size: 12, opacity: track.isShuffled ? 1 : 0.4, action: nowPlaying.toggleShuffle)
                .accessibilityValue(track.isShuffled ? "On" : "Off")
            IconButton(label: "Previous", symbol: "backward.fill", size: 15, action: nowPlaying.previous)
            IconButton(
                label: track.isPlaying ? "Pause" : "Play", symbol: track.isPlaying ? "pause.fill" : "play.fill",
                size: 20, action: nowPlaying.togglePlay
            )
            IconButton(label: "Next", symbol: "forward.fill", size: 15, action: nowPlaying.next)
            IconButton(
                label: "Repeat", symbol: track.repeatMode == .one ? "repeat.1" : "repeat",
                size: 12, opacity: track.repeatMode == .off ? 0.4 : 1, action: nowPlaying.cycleRepeat
            )
            .accessibilityValue(repeatDescription(track.repeatMode))
        }
    }

    private func repeatDescription(_ mode: Track.RepeatMode) -> String {
        switch mode {
        case .off: "Off"
        case .one: "One song"
        case .all: "All songs"
        }
    }
}

/// The album cover, or a music note when the player gave us none.
struct CoverView: View {
    let artwork: NSImage?
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.45, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: size, height: size)
                    .background(.white.opacity(0.14))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: cornerRadius))
        .accessibilityHidden(true)
    }
}
