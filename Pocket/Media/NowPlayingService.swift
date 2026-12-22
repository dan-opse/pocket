import AppKit
import SwiftUI

/// Knows what is playing and can control it. STUB: replaced by the media worker.
@Observable
final class NowPlayingService {
    private(set) var track: Track?
    private(set) var artwork: NSImage?
    /// Two or three colors taken from the cover. Never empty.
    private(set) var colors: [Color] = [.white, .gray]
    private(set) var errorMessage: String?

    init(track: Track? = nil) { self.track = track }

    func start() {}
    func stop() {}
    func togglePlay() {}
    func next() {}
    func previous() {}
    func seek(to position: TimeInterval) {}
    func toggleShuffle() {}
    func cycleRepeat() {}
}
