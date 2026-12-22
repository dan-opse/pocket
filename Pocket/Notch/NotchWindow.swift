// Adapted from Isle (MIT, (c) 2026 Matthew Hamilton). See Vendor/isle-LICENSE.txt
import AppKit
import SwiftUI

/// The clear, borderless window the notch is drawn in.
/// It is a non-activating panel so that clicking it never takes focus from the app you are using.
final class NotchWindow: NSPanel {
    init(content: some View) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = NotchHostingView(rootView: content)

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        // Without this we would not hear the pointer move while it is over the notch.
        acceptsMouseMovedEvents = true
        // Pocket is never the active app, and tooltips are normally hidden for those.
        allowsToolTipsWhenApplicationIsInactive = true
        // Let clicks through until the pointer is known to be on the notch.
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// AppKit normally pushes windows down below the menu bar. We want to sit on top of it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Makes the first click count. Usually it would only bring the window forward.
private final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
