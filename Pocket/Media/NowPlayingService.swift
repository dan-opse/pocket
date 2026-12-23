import AppKit
import SwiftUI

/// Knows what is playing and can control it.
@Observable
final class NowPlayingService {
    private(set) var track: Track?
    private(set) var artwork: NSImage?
    /// Two or three colors taken from the cover. Never empty.
    private(set) var colors: [Color] = ArtworkColors.fallback
    private(set) var errorMessage: String?

    private var adapter: AdapterProcess?
    private var listening: Task<Void, Never>?
    /// The last track exactly as the player sent it, without our own guesses.
    private var reported: Track?
    /// Takes back a button press's guess if the player never confirms it.
    private var undo: Task<Void, Never>?

    init(track: Track? = nil) { self.track = track }

    func start() {
        guard listening == nil else { return }
        listening = Task { await listen() }
    }

    func stop() {
        listening?.cancel()
        listening = nil
        adapter?.stop()
        adapter = nil
        clear()
    }

    func togglePlay() {
        changeClock { track, now in
            track.elapsed = track.position(at: now)
            track.isPlaying.toggle()
        }
        AdapterProcess.send(.togglePlay)
    }

    func next() { AdapterProcess.send(.next) }

    func previous() { AdapterProcess.send(.previous) }

    func seek(to position: TimeInterval) {
        guard let duration = track?.duration else { return }
        let position = min(max(position, 0), duration)
        changeClock { track, _ in track.elapsed = position }
        AdapterProcess.send(.seek(position))
    }

    func toggleShuffle() {
        guard let track else { return }
        AdapterProcess.send(.shuffle(!track.isShuffled))
    }

    /// Off, then repeat all, then repeat one, then off again.
    func cycleRepeat() {
        guard let track else { return }
        let next: Track.RepeatMode = switch track.repeatMode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
        AdapterProcess.send(.repeatMode(next))
    }

    func apply(_ update: NowPlayingUpdate) {
        var new = update.track
        // If the player has said nothing new about the position, keep what we show,
        // so an unrelated update does not undo a seek or pause we just made.
        if let shown = track, let old = reported, new?.title == old.title,
           new?.elapsed == old.elapsed, new?.measuredAt == old.measuredAt,
           new?.isPlaying == old.isPlaying {
            new?.elapsed = shown.elapsed
            new?.measuredAt = shown.measuredAt
            new?.isPlaying = shown.isPlaying
        } else {
            undo?.cancel()
        }
        reported = update.track
        track = new
        if let cover = update.cover {
            artwork = cover.image
            colors = cover.colors
        }
        errorMessage = nil
    }

    /// Shows the result of a button press at once, before the player confirms it.
    private func changeClock(_ change: (inout Track, Date) -> Void) {
        guard var new = track else { return }
        let now = Date.now
        change(&new, now)
        new.measuredAt = now
        track = new

        // Some players ignore a button. Go back to what they last said.
        undo?.cancel()
        undo = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { track = reported }
        }
    }

    /// Reads from the adapter until stopped, restarting it if it exits.
    private func listen() async {
        var failures = 0
        while !Task.isCancelled {
            let started = ContinuousClock.now
            await readUntilExit()
            if Task.isCancelled { return }

            // A long healthy run means this is a fresh problem, not a repeat.
            failures = started.duration(to: .now) > .seconds(60) ? 1 : failures + 1
            clear()
            if failures >= 3 {
                errorMessage = "Pocket can't read what is playing. It will keep trying."
            }
            // Wait 1, 2, 4 ... seconds, up to a minute.
            try? await Task.sleep(for: .seconds(min(1 << min(failures - 1, 6), 60)))
        }
    }

    private func readUntilExit() async {
        guard let adapter = try? AdapterProcess() else { return }
        self.adapter = adapter
        let decoder = NowPlayingDecoder()
        for await chunk in adapter.output {
            for update in await decoder.read(chunk) {
                if Task.isCancelled { return }
                apply(update)
            }
        }
        if !Task.isCancelled { adapter.stop() }
    }

    private func clear() {
        undo?.cancel()
        track = nil
        reported = nil
        artwork = nil
        colors = ArtworkColors.fallback
    }
}
