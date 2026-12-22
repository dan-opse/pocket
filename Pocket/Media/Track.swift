import Foundation

/// One song, as reported by whichever app is playing it.
struct Track: Equatable {
    enum RepeatMode: Int { case off = 1, one = 2, all = 3 }

    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval
    var isPlaying: Bool

    /// How far into the song it was (`elapsed`) at a known moment (`measuredAt`).
    /// The player only reports this now and then, so `position(at:)` works out the rest.
    var elapsed: TimeInterval
    var measuredAt: Date

    var isShuffled = false
    var repeatMode: RepeatMode = .off
    var appBundleID: String
    var appPID: pid_t?

    func position(at now: Date) -> TimeInterval {
        let extra = isPlaying ? now.timeIntervalSince(measuredAt) : 0
        return min(max(elapsed + extra, 0), max(duration, 0))
    }

    static let sample = Track(
        title: "A Song With Quite a Long Title", artist: "Sample Artist", album: "Sample Album",
        duration: 197, isPlaying: true, elapsed: 42, measuredAt: .now, appBundleID: "com.spotify.client"
    )
}
