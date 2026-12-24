import SwiftUI

/// How the notch looks. To add a theme, add a case here, then its name and its drawing below.
/// The raw value is what gets saved, so don't rename a case people already use.
enum NotchTheme: String, CaseIterable, Identifiable {
    case liquidGlass

    static let standard = NotchTheme.liquidGlass

    var id: Self { self }

    var title: String {
        switch self {
        case .liquidGlass: "Liquid Glass"
        }
    }
}

/// Everything behind the notch's content. This is the only place that draws a theme.
struct NotchBackground: View {
    let theme: NotchTheme
    let shape: NotchShape
    let isOpen: Bool

    var body: some View {
        switch theme {
        case .liquidGlass: LiquidGlassBackground(shape: shape, isOpen: isOpen)
        }
    }
}

/// Black while closed, so it looks like one piece with the camera housing. Open, all of it is glass.
private struct LiquidGlassBackground: View {
    let shape: NotchShape
    let isOpen: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private static let coverFade = 0.15
    /// How dark the glass is kept, so white text stays readable over a bright window.
    private static let dimming = 0.6

    /// Stays solid black for people who asked macOS for less transparency or more contrast.
    private var showsGlass: Bool { isOpen && !reduceTransparency && contrast != .increased }

    var body: some View {
        ZStack {
            // Always here, even with no glass to show, so that it grows and shrinks along with the notch.
            Color.clear
                .glassEffect(showsGlass ? .clear : .identity, in: shape)
                // Under the glass, so its bright edge still shows. Tinting it black instead only made it grey.
                .background(.black.opacity(Self.dimming), in: shape)
            shape.fill(.black)
                // Only the fade gets this timing. The size keeps the spring of the notch.
                .animation(.easeOut(duration: Self.coverFade)) { $0.opacity(showsGlass ? 0 : 1) }
        }
    }
}
