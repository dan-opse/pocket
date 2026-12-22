import AppKit
import SwiftUI

/// The clear, borderless window the notch is drawn in.
/// It is a non-activating panel so that clicking it never takes focus from the app you are using.
final class NotchWindow: NSPanel {
    var onKeyboardChange: ((_ isHere: Bool) -> Void)?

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
        // Only a click on a text box takes the keyboard from the app you are using.
        becomesKeyOnlyIfNeeded = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func becomeKey() {
        super.becomeKey()
        onKeyboardChange?(true)
    }

    override func resignKey() {
        super.resignKey()
        onKeyboardChange?(false)
    }

    /// Escape in a text box.
    override func cancelOperation(_ sender: Any?) { giveBackKeyboard() }

    /// Escape once the text box has gone. Then nothing turns the key into the call above.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { giveBackKeyboard() } else { super.keyDown(with: event) }
    }

    /// For views, which can't see the window they are in.
    static func giveBackKeyboard() {
        NSApp.windows.forEach { ($0 as? NotchWindow)?.giveBackKeyboard() }
    }

    /// macOS hands the keyboard back to the app in front when this window leaves the screen, even for an instant.
    func giveBackKeyboard() {
        guard isKeyWindow else { return }
        makeFirstResponder(nil)
        orderOut(nil)
        orderFrontRegardless()
    }

    /// AppKit normally pushes windows down below the menu bar. We want to sit on top of it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Makes the first click count. Usually it would only bring the window forward.
private final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
