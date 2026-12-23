import AppKit

/// Reports when the pointer may have moved to or from the notch, no matter which app is in front.
/// SwiftUI's own hover events can go missing in a window that never becomes active.
///
/// Hearing every mouse move costs power. So while the pointer is away, an invisible sensor window
/// over the notch waits for it to arrive, and only then are the moves followed.
final class PointerTracker {
    private var monitors: [Any] = []
    private var sensor: SensorWindow?
    private var onChange: () -> Void = {}

    func start(onChange: @escaping () -> Void) {
        self.onChange = onChange
        sensor = SensorWindow(onChange: onChange)
    }

    func stop() {
        follow(false)
        sensor?.close()
        sensor = nil
    }

    /// Puts the sensor where the pointer has to arrive, just under the notch window.
    /// It takes clicks there, so give it no more than what the notch covers.
    func watch(_ area: CGRect, below window: NSWindow) {
        guard let sensor, sensor.frame != area || !sensor.isVisible else { return }
        sensor.setFrame(area, display: false)
        sensor.order(.below, relativeTo: window.windowNumber)
    }

    /// Stops watching until `watch` is called again.
    func hide() {
        follow(false)
        sensor?.orderOut(nil)
    }

    /// Turns on or off hearing every mouse move and button release.
    func follow(_ isOn: Bool) {
        guard isOn == monitors.isEmpty else { return }
        // While moves are followed the sensor has no job, so it stays out of the way.
        sensor?.ignoresMouseEvents = isOn
        if isOn {
            let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseUp, .rightMouseUp]
            let onChange = onChange
            // Global sees events going to other apps, local sees the ones coming to Pocket.
            let global = NSEvent.addGlobalMonitorForEvents(matching: events) { _ in onChange() }
            let local = NSEvent.addLocalMonitorForEvents(matching: events) { event in
                onChange()
                return event
            }
            monitors = [global, local].compactMap { $0 }
        } else {
            monitors.forEach(NSEvent.removeMonitor)
            monitors = []
        }
    }
}

/// An empty window that says when the pointer enters or leaves it.
private final class SensorWindow: NSPanel {
    init(onChange: @escaping () -> Void) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = SensorView(onChange: onChange)
        isOpaque = false
        // Fully clear pixels would let the pointer fall through.
        backgroundColor = NSColor(white: 0, alpha: 0.001)
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        ignoresMouseEvents = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }

    /// AppKit normally pushes windows down below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class SensorView: NSView {
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect, .enabledDuringMouseDrag],
            owner: self
        ))
    }

    required init?(coder: NSCoder) { fatalError("Pocket has no storyboards") }

    override func mouseEntered(with event: NSEvent) { onChange() }
    override func mouseExited(with event: NSEvent) { onChange() }
}
