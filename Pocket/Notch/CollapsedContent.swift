import CoreGraphics

/// What sits on each side of the camera while the notch is closed, and the room it needs.
struct CollapsedContent: Equatable {
    var hasMusic: Bool
    /// The most urgent session, if one is worth showing.
    var session: AgentSession?

    static let coverSize: CGFloat = 22
    static let waveformWidth: CGFloat = 22
    static let glyphSize: CGFloat = 16
    static let spacing: CGFloat = 8
    static let cameraGap: CGFloat = 8
    static let outerPadding: CGFloat = 13

    /// Left: the cover, or the agent's color dot when there is no music.
    var leftWidth: CGFloat {
        if hasMusic { return Self.sideWidth([Self.coverSize]) }
        return Self.sideWidth(session == nil ? [] : [Self.glyphSize])
    }

    /// Right: the waveform, the agent's glyph, or both.
    var rightWidth: CGFloat {
        Self.sideWidth((hasMusic ? [Self.waveformWidth] : []) + (session == nil ? [] : [Self.glyphSize]))
    }

    /// The sides can differ in width, so the shape shifts to keep its gap exactly over the camera.
    func layout(around notch: CGSize) -> NotchLayout {
        NotchLayout(
            size: CGSize(width: leftWidth + notch.width + rightWidth, height: notch.height),
            xOffset: (rightWidth - leftWidth) / 2
        )
    }

    private static func sideWidth(_ items: [CGFloat]) -> CGFloat {
        guard !items.isEmpty else { return 0 }
        return cameraGap + items.reduce(0, +) + spacing * CGFloat(items.count - 1) + outerPadding
    }
}
