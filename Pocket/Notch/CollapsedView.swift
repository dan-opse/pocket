import SwiftUI

/// The closed notch: small items on each side of the camera and nothing underneath it.
struct CollapsedView: View {
    let model: NotchModel

    var body: some View {
        let content = model.collapsed

        HStack(spacing: 0) {
            left(content)
                .padding(.trailing, CollapsedContent.cameraGap)
                .frame(width: content.leftWidth, alignment: .trailing)
            Color.clear
                .frame(width: model.geometry.notchSize.width)
            right(content)
                .padding(.leading, CollapsedContent.cameraGap)
                .frame(width: content.rightWidth, alignment: .leading)
        }
        .frame(height: model.geometry.notchSize.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary(content))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.open() }
    }

    @ViewBuilder private func left(_ content: CollapsedContent) -> some View {
        if content.hasMusic {
            HStack(spacing: CollapsedContent.spacing) {
                CoverView(artwork: model.services.nowPlaying.artwork, size: CollapsedContent.coverSize, cornerRadius: 5)
                WaveformView(nowPlaying: model.services.nowPlaying, audio: model.services.audio)
                    .frame(width: CollapsedContent.waveformWidth, height: 16)
            }
        } else if let session = content.session {
            Circle()
                .fill(session.kind.color)
                .frame(width: 8, height: 8)
                .frame(width: CollapsedContent.glyphSize)
        }
    }

    @ViewBuilder private func right(_ content: CollapsedContent) -> some View {
        if let session = content.session {
            AgentGlyph(state: session.state, size: CollapsedContent.glyphSize)
        }
    }

    /// One sentence for VoiceOver, which can also open the notch from here.
    private func summary(_ content: CollapsedContent) -> String {
        var parts = ["Pocket"]
        if let track = model.track { parts.append("\(track.title), \(track.artist)") }
        if let session = content.session { parts.append("\(session.displayName), \(session.state.label)") }
        return parts.joined(separator: ". ")
    }
}
