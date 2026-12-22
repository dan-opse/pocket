// Adapted from Isle (MIT, (c) 2026 Matthew Hamilton). See Vendor/isle-LICENSE.txt
import Foundation

/// Loudness of the music in a few pitch bands, for the waveform.
@Observable
final class AudioLevels {
    static let bandCount = SpectrumAnalyzer.bandCount
    /// One value from 0 to 1 per band. Empty when not listening.
    private(set) var levels: [Double] = []
    private(set) var errorMessage: String?

    /// Without permission macOS sends pure silence instead of an error. A muted player does too.
    private static let silenceHint = "Pocket hears only silence from this player. It may be muted, "
        + "or permission may be off in System Settings, Privacy & Security, "
        + "Screen & System Audio Recording."
    private static let silenceLimit = 5.0  // seconds

    @ObservationIgnored private var app: TappedApp?
    @ObservationIgnored private var publishing: Task<Void, Never>?
    @ObservationIgnored private var smoother = LevelSmoother()
    private let tap = ProcessTap()

    /// Listens to one app. Safe to call repeatedly with the same values.
    func follow(appBundleID: String, pid: pid_t?) {
        let newApp = TappedApp(bundleID: appBundleID, pid: pid)
        guard newApp != app else { return }
        if newApp.bundleID != app?.bundleID { clear() }
        app = newApp
        tap.follow(newApp) { [weak self] state in
            // Setup is slow, so the answer can arrive after we have moved on to another app.
            guard let self, self.app?.bundleID == appBundleID else { return }
            self.apply(state)
        }
    }

    func stop() {
        guard app != nil else { return }
        app = nil
        tap.stop()
        clear()
    }

    private func apply(_ state: ProcessTap.State) {
        clear()
        switch state {
        case .waiting: break
        case .listening(let analyzer): startPublishing(from: analyzer)
        case .failed(let message): errorMessage = message
        }
    }

    private func clear() {
        publishing?.cancel()
        publishing = nil
        smoother = LevelSmoother()
        errorMessage = nil
        if !levels.isEmpty { levels = [] }
    }

    /// Reads the analyzer 30 times a second. Sound arrives far more often than bars need redrawing.
    private func startPublishing(from analyzer: SpectrumAnalyzer) {
        publishing = Task { [weak self] in
            while !Task.isCancelled, self != nil {
                self?.update(from: analyzer)
                try? await Task.sleep(for: .seconds(1.0 / 30))
            }
        }
    }

    /// Long pure silence empties `levels`, so the waveform invents its movement instead of lying
    /// flat. We keep reading, so real sound brings the true levels back.
    private func update(from analyzer: SpectrumAnalyzer) {
        let peaks = analyzer.takePeaks()
        let hint = analyzer.secondsOfSilence >= Self.silenceLimit ? Self.silenceHint : nil
        if errorMessage != hint { errorMessage = hint }
        if hint == nil {
            publish(peaks)
        } else if !levels.isEmpty {
            levels = []
        }
    }

    /// Setting `levels` redraws the waveform, so only do it when something changed.
    private func publish(_ peaks: SpectrumAnalyzer.Bands) {
        smoother.update(toward: peaks)
        if smoother.levels != levels { levels = smoother.levels }
    }
}
