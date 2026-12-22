// Adapted from Isle (MIT, (c) 2026 Matthew Hamilton). See Vendor/isle-LICENSE.txt
import SwiftUI

/// Draws the waveform with Core Animation layers.
/// We describe the swinging once and macOS plays it, so Pocket itself sleeps while the bars move.
final class WaveformBarsView: NSView {
    var colors: [Color] = [] {
        didSet { if colors != oldValue { showColors() } }
    }
    var movement = WaveformMovement.dots {
        didSet { if movement != oldValue { movementChanged(from: oldValue) } }
    }

    /// One gradient behind all the bars. The bars are its mask: it only shows where they are.
    private let gradient = CAGradientLayer()
    private let bars = swings.map { _ in CALayer() }

    /// Each bar swings at its own speed. Even speeds would look like a wave marching past.
    private static let swings: [(speed: Double, start: Double)] = [
        (4.6, 0), (6.3, 0.9), (3.8, 1.8), (7.4, 0.45), (5.2, 2.3), (3.3, 1.35),
    ]
    private static let middle = 0.55
    private static let reach = 0.35
    private static let spacing: CGFloat = 2

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        let mask = CALayer()
        for bar in bars {
            // Any solid color works, since a mask only uses how opaque it is.
            bar.backgroundColor = .black
            mask.addSublayer(bar)
        }
        gradient.mask = mask
        layer?.addSublayer(gradient)
    }

    required init?(coder: NSCoder) { fatalError("Pocket has no storyboards") }

    // MARK: When to redraw

    /// Runs when the view gets its size.
    override func layout() {
        super.layout()
        withoutAutomaticAnimation {
            gradient.frame = bounds
            gradient.mask?.frame = bounds
            for (index, bar) in bars.enumerated() {
                bar.bounds.size.width = barWidth
                bar.cornerRadius = barWidth / 2
                bar.position = CGPoint(x: barWidth / 2 + CGFloat(index) * (barWidth + Self.spacing), y: bounds.midY)
            }
            showMovement()
        }
    }

    /// Layers can lose their animations while they are off screen, so set them up again on return.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { needsLayout = true }
    }

    private func showColors() {
        withoutAutomaticAnimation { gradient.colors = colors.map { NSColor($0).cgColor } }
    }

    private func movementChanged(from old: WaveformMovement) {
        withoutAutomaticAnimation {
            if case .levels = old, case .levels = movement {
                // New live levels arrive 30 times a second, which is smooth enough as it is.
                showMovement()
            } else {
                let oldHeights = bars.map { ($0.presentation() ?? $0).bounds.height }
                showMovement()
                blend(from: oldHeights)
            }
        }
    }

    // MARK: Moving the bars

    private func showMovement() {
        for (index, bar) in bars.enumerated() {
            bar.removeAnimation(forKey: "swing")
            switch movement {
            case .dots: bar.bounds.size.height = height(of: 0)
            case .levels(let levels): bar.bounds.size.height = height(of: levels[index])
            case .swinging: swing(bar, speed: Self.swings[index].speed, start: Self.swings[index].start)
            }
        }
    }

    /// Repeats forever between a low and a high point, slowing down at both ends like a pendulum.
    private func swing(_ bar: CALayer, speed: Double, start: Double) {
        bar.bounds.size.height = height(of: Self.middle + Self.reach * sin(start))

        let swing = CABasicAnimation(keyPath: "bounds.size.height")
        swing.fromValue = height(of: Self.middle - Self.reach)
        swing.toValue = height(of: Self.middle + Self.reach)
        swing.timingFunction = CAMediaTimingFunction(controlPoints: 0.37, 0, 0.63, 1)
        swing.duration = .pi / speed
        swing.autoreverses = true
        swing.repeatCount = .infinity
        // Skips ahead, so the bars do not all start from their low point together.
        swing.timeOffset = (start + .pi / 2) / speed
        // 30 frames a second is plenty for bars this small, and it is less work for macOS.
        swing.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        bar.add(swing, forKey: "swing")
    }

    /// Hides the jump to a new movement. Each bar starts with its old height added on top, which then fades to nothing.
    private func blend(from oldHeights: [CGFloat]) {
        for (bar, oldHeight) in zip(bars, oldHeights) {
            let blend = CABasicAnimation(keyPath: "bounds.size.height")
            blend.isAdditive = true
            blend.fromValue = oldHeight - bar.bounds.height
            blend.toValue = 0
            blend.duration = 0.3
            blend.timingFunction = CAMediaTimingFunction(name: .easeOut)
            bar.add(blend, forKey: "blend")
        }
    }

    // MARK: Sizes

    private var barWidth: CGFloat {
        let gaps = Self.spacing * CGFloat(bars.count - 1)
        return max(0, (bounds.width - gaps) / CGFloat(bars.count))
    }

    /// Never shorter than it is wide, so a silent bar is a round dot.
    private func height(of level: Double) -> CGFloat { max(barWidth, bounds.height * level) }

    /// Layers animate every change by default. Here we choose which changes are animated.
    private func withoutAutomaticAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
