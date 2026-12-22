// Adapted from Isle (MIT, (c) 2026 Matthew Hamilton). See Vendor/isle-LICENSE.txt
import Accelerate
import CoreAudio
import Synchronization

/// Turns raw sound into one loudness value (0 to 1) per pitch band, bass first.
///
/// Core Audio calls `process` on its own realtime thread, where being late causes glitches.
/// So all memory is set aside in `init`, and nothing here waits for another thread.
///
/// `@unchecked Sendable` is safe because each part has one clear owner: the constants never
/// change, the buffers and `newSampleCount` are used only by the audio thread, and the values
/// both threads share (`peaks`, `callbackCount`, `silentFrames`) are a `Mutex` and two `Atomic`s.
nonisolated final class SpectrumAnalyzer: @unchecked Sendable {
    static let bandCount = 6
    /// Fixed-size, so copying it between threads never allocates memory.
    typealias Bands = InlineArray<6, Float>

    private static let fftSize = 1024
    private static let binCount = fftSize / 2
    private static let log2Size = vDSP_Length(10)  // 2 to the power of 10 is 1024
    /// How many new samples to collect before measuring again. Half a window, so windows overlap.
    private static let hopSize = 512
    private static let silence: Float = 0.0001

    private let sampleRate: Double
    private let bandBins: [Range<Int>]
    private let fftSetup: FFTSetup
    private let window = makeBuffer(fftSize)
    private let incoming = makeBuffer(fftSize)
    /// The latest 1024 samples, oldest first. One callback usually brings fewer than that.
    private let history = makeBuffer(fftSize)
    private let windowed = makeBuffer(fftSize)
    private let real = makeBuffer(binCount)
    private let imaginary = makeBuffer(binCount)
    private let magnitudes = makeBuffer(binCount)
    private var newSampleCount = 0

    private let peaks = Mutex(Bands(repeating: 0))
    private let callbackCount = Atomic<Int>(0)
    /// How many samples in a row were exactly zero, up to now.
    private let silentFrames = Atomic<Int>(0)

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        bandBins = Self.makeBandBins(sampleRate: sampleRate)
        fftSetup = vDSP_create_fftsetup(Self.log2Size, FFTRadix(kFFTRadix2))!
        vDSP_hann_window(window, vDSP_Length(Self.fftSize), Int32(vDSP_HANN_DENORM))
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
        for buffer in [window, incoming, history, windowed, real, imaginary, magnitudes] {
            buffer.deallocate()
        }
    }

    // MARK: - Called from the app

    /// How many times Core Audio has delivered sound. If it stops growing, the tap has stalled.
    var callbacksReceived: Int { callbackCount.load(ordering: .relaxed) }

    /// How long the delivered sound has been exactly zero. Even quiet music is never that silent.
    /// Counts sound, not time, so it stands still if Core Audio stops delivering.
    var secondsOfSilence: Double { Double(silentFrames.load(ordering: .relaxed)) / sampleRate }

    /// The loudest each band has been since the last call. All zero if no sound arrived.
    func takePeaks() -> Bands {
        peaks.withLock { peaks in
            let result = peaks
            peaks = Bands(repeating: 0)
            return result
        }
    }

    // MARK: - Called on the audio thread
    // Loops that count use `while` here, because `for i in 0..<n` allocates memory in Debug builds.

    /// Takes in one delivery of 32-bit float sound, which is what process taps always produce.
    func process(_ bufferList: UnsafePointer<AudioBufferList>) {
        callbackCount.add(1, ordering: .relaxed)
        let count = mixToMono(bufferList)
        guard count > 0 else { return }

        countSilence(count, delivered: frameCount(of: bufferList.pointee.mBuffers))
        addToHistory(count)
        newSampleCount += count
        guard newSampleCount >= Self.hopSize else { return }
        newSampleCount = 0

        // Skipping silence is what keeps a paused player almost free.
        guard isAudible() else { return }
        measureSpectrum()
        recordPeaks()
    }

    /// Averages every channel into `incoming`. Returns how many samples it wrote, at most 1024.
    /// Stereo can arrive as one buffer (left, right, left, right...) or as one buffer per channel.
    private func mixToMono(_ bufferList: UnsafePointer<AudioBufferList>) -> Int {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: bufferList))
        var count = Self.fftSize
        var channelTotal = 0
        for buffer in buffers {
            guard buffer.mData != nil, buffer.mNumberChannels > 0 else { return 0 }
            count = min(count, frameCount(of: buffer))
            channelTotal += Int(buffer.mNumberChannels)
        }
        guard channelTotal > 0, count > 0 else { return 0 }

        vDSP_vclr(incoming, 1, vDSP_Length(count))
        for buffer in buffers {
            let channels = Int(buffer.mNumberChannels)
            // If more arrived than we can use, keep the newest part.
            let firstFrame = frameCount(of: buffer) - count
            let samples = buffer.mData!.assumingMemoryBound(to: Float.self) + firstFrame * channels
            var channel = 0
            while channel < channels {
                vDSP_vadd(samples + channel, channels, incoming, 1, incoming, 1, vDSP_Length(count))
                channel += 1
            }
        }
        var share = 1 / Float(channelTotal)
        vDSP_vsmul(incoming, 1, &share, incoming, 1, vDSP_Length(count))
        return count
    }

    private func frameCount(of buffer: AudioBuffer) -> Int {
        Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * Int(buffer.mNumberChannels))
    }

    /// `delivered` can be more than the `count` samples we kept from this callback.
    private func countSilence(_ count: Int, delivered: Int) {
        var loudest: Float = 0
        vDSP_maxmgv(incoming, 1, &loudest, vDSP_Length(count))
        if loudest == 0 {
            silentFrames.add(delivered, ordering: .relaxed)
        } else {
            silentFrames.store(0, ordering: .relaxed)
        }
    }

    /// Slides the old samples down and puts the new ones at the end.
    private func addToHistory(_ count: Int) {
        let kept = Self.fftSize - count
        history.update(from: history + count, count: kept)
        (history + kept).update(from: incoming, count: count)
    }

    private func isAudible() -> Bool {
        var loudness: Float = 0
        vDSP_rmsqv(history, 1, &loudness, vDSP_Length(Self.fftSize))
        return loudness > Self.silence && loudness.isFinite
    }

    /// Fills `magnitudes` with how strong each pitch is. A full-volume pure tone measures about 1.
    private func measureSpectrum() {
        let bins = vDSP_Length(Self.binCount)
        // Fading the edges of the window stops one loud pitch from leaking into every band.
        vDSP_vmul(history, 1, window, 1, windowed, 1, vDSP_Length(Self.fftSize))

        var split = DSPSplitComplex(realp: real, imagp: imaginary)
        windowed.withMemoryRebound(to: DSPComplex.self, capacity: Self.binCount) { pairs in
            vDSP_ctoz(pairs, 2, &split, 1, bins)
        }
        vDSP_fft_zrip(fftSetup, &split, 1, Self.log2Size, FFTDirection(FFT_FORWARD))
        vDSP_zvabs(&split, 1, magnitudes, 1, bins)

        var scale = 2 / Float(Self.fftSize)
        vDSP_vsmul(magnitudes, 1, &scale, magnitudes, 1, bins)
    }

    /// Shares this measurement with the app. If the app is reading at this exact moment we skip
    /// it rather than wait. Another measurement follows about 10 ms later.
    private func recordPeaks() {
        _ = peaks.withLockIfAvailable { peaks in
            var band = 0
            while band < Self.bandCount {
                peaks[band] = max(peaks[band], level(ofBand: band))
                band += 1
            }
        }
    }

    /// The band's strongest pitch on a 0 to 1 scale. Ears judge loudness in decibels, so we do too.
    private func level(ofBand band: Int) -> Float {
        let bins = bandBins[band]
        var strongest: Float = 0
        vDSP_maxv(magnitudes + bins.lowerBound, 1, &strongest, vDSP_Length(bins.count))

        let decibels = 20 * log10(max(strongest, 1e-7))
        let trebleBoost = Float(band) * 3  // music gets quieter as pitch rises
        // -65 dB is the bottom of the bar. The 70 dB range leaves headroom above loud music.
        return min(max((decibels + trebleBoost + 65) / 70, 0), 1)
    }

    // MARK: - Setup

    private static func makeBuffer(_ count: Int) -> UnsafeMutablePointer<Float> {
        let buffer = UnsafeMutablePointer<Float>.allocate(capacity: count)
        buffer.initialize(repeating: 0, count: count)
        return buffer
    }

    /// Splits 60 Hz to 10 kHz into bands that each cover the same musical distance.
    /// Even steps in Hz would put nearly all of the music in the first bar.
    private static func makeBandBins(sampleRate: Double) -> [Range<Int>] {
        let hertzPerBin = sampleRate / Double(fftSize)
        var edges: [Int] = []
        for index in 0...bandCount {
            let frequency = 60 * pow(10_000 / 60, Double(index) / Double(bandCount))
            let bin = Int((frequency / hertzPerBin).rounded())
            // Every band needs at least one bin. Bin 0 is not a pitch, so start at 1.
            edges.append(max(bin, (edges.last ?? 0) + 1))
        }
        return (0..<bandCount).map { band in
            // At low sample rates the top edge can lie past the last bin.
            let end = min(edges[band + 1], binCount)
            return min(edges[band], end - 1)..<end
        }
    }
}

/// Makes the bars jump up quickly and fall back slowly, like a classic volume meter.
nonisolated struct LevelSmoother {
    private(set) var levels = [Double](repeating: 0, count: SpectrumAnalyzer.bandCount)

    /// Moves one step toward the new peaks. Call at a steady rate.
    mutating func update(toward peaks: SpectrumAnalyzer.Bands) {
        for band in levels.indices {
            let target = Double(peaks[band])
            let speed = target > levels[band] ? 0.8 : 0.25
            levels[band] += (target - levels[band]) * speed
            // Easing never quite reaches zero, so finish the job. Then silence stops all updates.
            if levels[band] < 0.005 { levels[band] = 0 }
        }
    }
}
