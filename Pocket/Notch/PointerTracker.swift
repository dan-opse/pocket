import AppKit

/// Reports whenever the pointer may have moved, no matter which app is in front.
/// SwiftUI's own hover events can go missing in a window that never becomes active.
final class PointerTracker {
    private var monitors: [Any] = []

    func start(onChange: @escaping () -> Void) {
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseUp, .rightMouseUp]
        // Global sees events going to other apps, local sees the ones coming to Pocket.
        let global = NSEvent.addGlobalMonitorForEvents(matching: events) { _ in onChange() }
        let local = NSEvent.addLocalMonitorForEvents(matching: events) { event in
            onChange()
            return event
        }
        monitors = [global, local].compactMap { $0 }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }
}
