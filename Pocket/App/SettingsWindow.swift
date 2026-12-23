import AppKit
import SwiftUI

/// The window Settings opens in. It can be resized, and it remembers its size and place.
final class SettingsWindow: NSWindow {
    private static let savedFrameName = "PocketSettings"

    init(content: some View) {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 715, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        let host = NSHostingController(rootView: content)
        // Lets the page title and the sidebar reach the window's own title bar.
        host.sceneBridgingOptions = [.title, .toolbars]
        // Only the smallest size comes from the content. The rest is up to the user.
        host.sizingOptions = [.minSize]
        contentViewController = host
        isReleasedWhenClosed = false
        toolbarStyle = .unified

        setContentSize(CGSize(width: 715, height: 620))
        center()
        setFrameUsingName(Self.savedFrameName)
        setFrameAutosaveName(Self.savedFrameName)
    }
}
