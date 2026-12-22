// Adapted from Isle (MIT, (c) 2026 Matthew Hamilton). See Vendor/isle-LICENSE.txt
import SwiftUI

/// One line of text that scrolls sideways when it is too long to fit. Short text stays still.
struct MarqueeText: View {
    let text: String
    let font: Font

    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var scrolls: Bool { textWidth > boxWidth && !reduceMotion }

    var body: some View {
        // This copy sets the row's size. It hides once the moving copy takes over.
        line
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(scrolls ? 0 : 1)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
            .background { fullWidthRuler }
            .overlay(alignment: .leading) {
                if scrolls {
                    ScrollingLine(line: line, textWidth: textWidth)
                        .id(text) // A new song starts scrolling from the beginning.
                }
            }
            .mask { edgeFade }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
    }

    private var line: some View { Text(text).font(font).lineLimit(1) }

    /// An invisible copy that is never cut short, to learn how wide the text really is.
    private var fullWidthRuler: some View {
        line.fixedSize().hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
    }

    private var edgeFade: some View {
        HStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, scrolls ? .clear : .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 16)
        }
    }
}

/// Two copies chasing each other, so the text loops without a jump.
private struct ScrollingLine<Line: View>: View {
    let line: Line
    let textWidth: CGFloat
    @State private var start = Date.now

    private let gap: CGFloat = 48
    private let pointsPerSecond = 28.0
    private let pause = 2.0

    var body: some View {
        TimelineView(.animation) { context in
            HStack(spacing: gap) {
                line.fixedSize()
                line.fixedSize()
            }
            .offset(x: offset(after: context.date.timeIntervalSince(start)))
        }
    }

    /// Rest at the start, then slide until the second copy is where the first one was.
    private func offset(after time: TimeInterval) -> CGFloat {
        let distance = textWidth + gap
        let lap = pause + distance / pointsPerSecond
        let moving = time.truncatingRemainder(dividingBy: lap) - pause
        return moving > 0 ? -moving * pointsPerSecond : 0
    }
}
