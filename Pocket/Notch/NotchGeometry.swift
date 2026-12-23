import AppKit

/// Where the notch is on the screen, and how big the window around it must be.
struct NotchGeometry: Equatable {
    /// Size of the camera housing, or of the pill we draw when there is none.
    let notchSize: CGSize
    let screenFrame: CGRect

    static let openWidth: CGFloat = 520
    /// Tallest a list gets below the camera housing.
    /// It cuts through the sixth agent row on purpose, to hint that the list scrolls.
    static let maxContentHeight: CGFloat = 188
    /// Spare room so the opening spring can overshoot without being cut off.
    private static let springRoom: CGFloat = 30

    init(screen: NSScreen) {
        screenFrame = screen.frame
        notchSize = Self.housingSize(of: screen) ?? CGSize(width: 180, height: Self.menuBarHeight(of: screen))
    }

    /// Keeps the pill inside the menu bar, so it does not cover the window below.
    /// A hidden menu bar measures 0, so there is a minimum that still fits the cover and tabs.
    private static func menuBarHeight(of screen: NSScreen) -> CGFloat {
        min(max(screen.frame.maxY - screen.visibleFrame.maxY, 24), 40)
    }

    /// The screen the user chose. If they chose none, or it is unplugged, the one with a real notch,
    /// and otherwise the main screen.
    static func current(preferring screenID: String?) -> NotchGeometry? {
        let screens = NSScreen.screens
        let chosen = screenID.flatMap { id in screens.first { $0.permanentID == id } }
        let screen = chosen ?? screens.first { housingSize(of: $0) != nil } ?? screens.first
        return screen.map { NotchGeometry(screen: $0) }
    }

    /// macOS only reports the free areas on each side of the camera, so the notch is the gap between them.
    private static func housingSize(of screen: NSScreen) -> CGSize? {
        guard screen.safeAreaInsets.top > 0,
              let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea
        else { return nil }
        let width = screen.frame.width - left.width - right.width
        return width > 0 ? CGSize(width: width, height: screen.safeAreaInsets.top) : nil
    }

    /// The window's one and only frame. It never resizes; only its content does.
    var windowFrame: CGRect {
        frame(for: NotchLayout(size: CGSize(
            width: Self.openWidth + Self.springRoom * 2,
            height: notchSize.height + max(Self.maxContentHeight, AgentDetailView.height) + Self.springRoom
        )))
    }

    /// Where a layout lands on the screen. AppKit counts y upwards from the bottom.
    func frame(for layout: NotchLayout) -> CGRect {
        CGRect(
            x: screenFrame.midX - layout.size.width / 2 + layout.xOffset,
            y: screenFrame.maxY - layout.size.height,
            width: layout.size.width,
            height: layout.size.height
        )
    }
}

/// Size of the drawn shape, and how far it sits off centre.
struct NotchLayout: Equatable {
    var size: CGSize
    var xOffset: CGFloat = 0
}
