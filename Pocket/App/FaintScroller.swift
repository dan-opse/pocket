import AppKit
import SwiftUI

extension View {
    /// Gives the scroll view this sits in a thin, see-through scroll bar. Use it on something inside the scroll view.
    func faintScroller() -> some View {
        background { ScrollerFinder().accessibilityHidden(true) }
    }
}

/// SwiftUI can only show or hide scroll bars, so this finds the AppKit scroll view and swaps in our own.
private struct ScrollerFinder: NSViewRepresentable {
    func makeNSView(context: Context) -> FinderView { FinderView() }
    func updateNSView(_ view: FinderView, context: Context) { view.install() }

    final class FinderView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            install()
        }

        func install() {
            guard let scrollView = enclosingScrollView, !(scrollView.verticalScroller is FaintScroller) else { return }
            scrollView.verticalScroller = FaintScroller()
        }
    }
}

/// A thin bar with no track behind it. It darkens a little under the pointer so it is easy to grab.
private final class FaintScroller: NSScroller {
    private static let thickness: CGFloat = 3
    private var isHovered = false { didSet { needsDisplay = true } }

    override class var isCompatibleWithOverlayScrollers: Bool { true }
    override class func scrollerWidth(for controlSize: ControlSize, scrollerStyle: Style) -> CGFloat { 10 }

    override func draw(_ dirtyRect: NSRect) { drawKnob() }
    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func drawKnob() {
        let knob = rect(for: .knob)
        guard knob.height > 0, knobProportion < 1 else { return }
        let bar = CGRect(x: bounds.midX - Self.thickness / 2, y: knob.minY + 2, width: Self.thickness, height: knob.height - 4)
        NSColor.labelColor.withAlphaComponent(isHovered ? 0.3 : 0.12).setFill()
        NSBezierPath(roundedRect: bar, xRadius: Self.thickness / 2, yRadius: Self.thickness / 2).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
}
