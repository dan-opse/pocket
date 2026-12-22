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

/// Eight dots with a bright one going round. It ticks in steps, which costs far less than a smooth spin.
private struct Spinner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let dots = 8
    private static let secondsPerStep = 0.12

    var body: some View {
        if reduceMotion {
            ring(step: Self.dots)
        } else {
            TimelineView(.periodic(from: .distantPast, by: Self.secondsPerStep)) { context in
                ring(step: Int(context.date.timeIntervalSinceReferenceDate / Self.secondsPerStep))
            }
        }
    }

    private func ring(step: Int) -> some View {
        Canvas { canvas, size in
            let dot = size.width * 0.2
            let radius = (size.width - dot) / 2
            for index in 0..<Self.dots {
                let angle = Double(index) / Double(Self.dots) * 2 * .pi
                let center = CGPoint(x: size.width / 2 + radius * cos(angle), y: size.height / 2 + radius * sin(angle))
                // Dots fade the longer ago the bright one passed them.
                let age = (step - index) % Self.dots
                canvas.fill(
                    Path(ellipseIn: CGRect(x: center.x - dot / 2, y: center.y - dot / 2, width: dot, height: dot)),
                    with: .color(.white.opacity(1 - Double(age) * 0.11))
                )
            }
        }
    }
}
