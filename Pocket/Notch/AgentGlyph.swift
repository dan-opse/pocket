import SwiftUI

/// How each agent state looks in the notch.
extension AgentState {
    /// Sessions that are only open or ready stay out of the closed notch.
    var showsWhenCollapsed: Bool {
        switch self {
        case .needsApproval, .failed, .working, .done: true
        case .running, .idle: false
        }
    }

    var canBeDismissed: Bool {
        switch self {
        case .needsApproval, .failed, .done: true
        case .working, .running, .idle: false
        }
    }

    var tint: Color {
        switch self {
        case .needsApproval: .yellow
        case .failed: .red
        case .done: .green
        case .working: .white
        case .running, .idle: .white.opacity(0.5)
        }
    }

    fileprivate var symbol: String? {
        switch self {
        case .needsApproval: "exclamationmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .done: "checkmark.circle.fill"
        case .running, .idle: "circle"
        case .working: nil
        }
    }
}

/// A small sign for what an agent is doing: a symbol, or a spinner while it works.
struct AgentGlyph: View {
    let state: AgentState
    let size: CGFloat

    var body: some View {
        Group {
            if let symbol = state.symbol {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.9, weight: .semibold))
                    .foregroundStyle(state.tint)
            } else {
                Spinner()
                    .padding(1)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Eight dots with a bright one going round.
private struct Spinner: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> SpinnerView { SpinnerView() }

    func updateNSView(_ view: SpinnerView, context: Context) { view.isSpinning = !reduceMotion }
}

/// A ring of dots that macOS turns for us, so Pocket itself sleeps while it spins.
private final class SpinnerView: NSView {
    var isSpinning = false {
        didSet { if isSpinning != oldValue { needsLayout = true } }
    }

    private let ring = CALayer()
    private let dots = (0..<8).map { _ in CALayer() }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for (index, dot) in dots.enumerated() {
            dot.backgroundColor = .white
            // The first dot is the bright one, and those behind it fade.
            dot.opacity = 1 - Float(index) * 0.11
            ring.addSublayer(dot)
        }
        layer?.addSublayer(ring)
    }

    required init?(coder: NSCoder) { fatalError("Pocket has no storyboards") }

    override func layout() {
        super.layout()
        // Layers animate every change by default, and here the dots should just be in place.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.frame = bounds
        placeDots()
        CATransaction.commit()

        ring.removeAnimation(forKey: "spin")
        if isSpinning { spin() }
    }

    /// Layers can lose their animations while they are off screen, so set them up again on return.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { needsLayout = true }
    }

    private func placeDots() {
        let size = bounds.width * 0.2
        let radius = (bounds.width - size) / 2
        for (index, dot) in dots.enumerated() {
            let angle = Double(index) / Double(dots.count) * 2 * .pi
            dot.bounds.size = CGSize(width: size, height: size)
            dot.cornerRadius = size / 2
            dot.position = CGPoint(x: bounds.midX + radius * cos(angle), y: bounds.midY + radius * sin(angle))
        }
    }

    /// Turns clockwise in steps of one dot, so each dot seems to light up in turn.
    private func spin() {
        let spin = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        spin.values = dots.indices.map { -Double($0) / Double(dots.count) * 2 * .pi }
        spin.calculationMode = .discrete
        spin.duration = 0.12 * Double(dots.count)
        spin.repeatCount = .infinity
        ring.add(spin, forKey: "spin")
    }
}
