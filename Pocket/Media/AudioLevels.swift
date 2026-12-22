import Foundation

/// Loudness of the music in a few pitch bands, for the waveform. STUB: replaced by the audio worker.
@Observable
final class AudioLevels {
    static let bandCount = 6
    /// One value from 0 to 1 per band. Empty when not listening.
    private(set) var levels: [Double] = []
    private(set) var errorMessage: String?

    /// Listens to one app. Safe to call repeatedly with the same values.
    func follow(appBundleID: String, pid: pid_t?) {}
    func stop() {}
}
