import AppKit
import SwiftUI

/// One song, as reported by whichever app is playing it.
nonisolated struct Track: Equatable {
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
    /// Seconds of song per second of clock: 2 for a podcast at double speed.
    var playbackRate: Double = 1

    var isShuffled = false
    var repeatMode: RepeatMode = .off
    var appBundleID: String
    var appPID: pid_t?

    func position(at now: Date) -> TimeInterval {
        let extra = isPlaying ? now.timeIntervalSince(measuredAt) * playbackRate : 0
        return min(max(elapsed + extra, 0), max(duration, 0))
    }

    static let sample = Track(
        title: "A Song With Quite a Long Title", artist: "Sample Artist", album: "Sample Album",
        duration: 197, isPlaying: true, elapsed: 42, measuredAt: .now, appBundleID: "com.spotify.client"
    )
}

/// What one message from the player changed.
nonisolated struct NowPlayingUpdate {
    /// nil when nothing is playing.
    var track: Track?
    /// nil when the cover is the same as before.
    var cover: Cover?

    struct Cover {
        var image: NSImage?
        var colors: [Color]
    }
}

/// Turns the adapter's output into updates. An actor, so that big cover images
/// are decoded away from the main thread.
actor NowPlayingDecoder {
    private var splitter = LineSplitter()
    /// Everything known right now, under the adapter's own key names.
    private var state: [String: Any] = [:]
    /// Our own position, used after a pause or speed change that came without one.
    /// Kept apart from `state`, so the player's next report simply replaces it.
    private var estimate: (elapsed: TimeInterval, measuredAt: Date)?

    func read(_ chunk: Data) -> [NowPlayingUpdate] {
        splitter.add(chunk).compactMap(decode)
    }

    /// Returns nil for a line that is not a valid message.
    private func decode(_ line: Data) -> NowPlayingUpdate? {
        guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              message["type"] as? String == "data",
              let payload = message["payload"] as? [String: Any]
        else { return nil }

        let isDiff = message["diff"] as? Bool ?? false
        merge(payload, isDiff: isDiff)
        let coverChanged = !isDiff || payload["artworkData"] != nil
        return NowPlayingUpdate(track: makeTrack(), cover: coverChanged ? makeCover() : nil)
    }

    /// A full message replaces everything. A diff only lists changes, and null removes a key.
    private func merge(_ payload: [String: Any], isDiff: Bool) {
        let before = makeTrack()
        if !isDiff { state = [:] }
        for (key, value) in payload {
            state[key] = value is NSNull ? nil : value
        }

        let positionKeys = ["title", "elapsedTimeMicros", "timestampEpochMicros"]
        if !isDiff || positionKeys.contains(where: { payload[$0] != nil }) {
            estimate = nil
        } else if let before, let after = makeTrack(),
                  before.isPlaying != after.isPlaying || before.playbackRate != after.playbackRate {
            // Count on from where we were, or the song would appear to jump.
            let now = Date.now
            estimate = (before.position(at: now), now)
        }
    }

    private func makeTrack() -> Track? {
        // The parent is the app the user knows (Safari, not its hidden web process).
        let app = state["parentApplicationBundleIdentifier"] ?? state["bundleIdentifier"]
        guard let title = state["title"] as? String, let appID = app as? String else { return nil }
        // Paused players report a speed of 0, which is not the speed they will resume at.
        let rate = state["playbackRate"] as? Double ?? 1
        // Some streams claim an absurd length, too big for the progress bar to display.
        let length = seconds("durationMicros") ?? 0
        let measured = seconds("timestampEpochMicros").map(Date.init(timeIntervalSince1970:))
        return Track(
            title: title,
            artist: state["artist"] as? String ?? "",
            album: state["album"] as? String ?? "",
            duration: length < 7 * 24 * 3600 ? length : 0,
            isPlaying: state["playing"] as? Bool ?? false,
            elapsed: estimate?.elapsed ?? seconds("elapsedTimeMicros") ?? 0,
            measuredAt: estimate?.measuredAt ?? measured ?? .now,
            playbackRate: rate > 0 ? rate : 1,
            isShuffled: (state["shuffleMode"] as? Int ?? 1) != 1,
            repeatMode: (state["repeatMode"] as? Int).flatMap(Track.RepeatMode.init) ?? .off,
            appBundleID: appID,
            appPID: (state["processIdentifier"] as? Int).map { pid_t($0) }
        )
    }

    private func makeCover() -> NowPlayingUpdate.Cover {
        guard let text = state["artworkData"] as? String,
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let bitmap = NSBitmapImageRep(data: data)?.cgImage
        else { return .init(image: nil, colors: ArtworkColors.fallback) }

        // Size in pixels, because the file's DPI setting can make AppKit think it is smaller.
        let image = NSImage(cgImage: bitmap, size: NSSize(width: bitmap.width, height: bitmap.height))
        return .init(image: image, colors: ArtworkColors.colors(from: bitmap))
    }

    /// Reads one of the adapter's microsecond values, in seconds.
    private func seconds(_ key: String) -> TimeInterval? {
        (state[key] as? NSNumber).map { $0.doubleValue / 1_000_000 }
    }
}
