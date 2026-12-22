import SwiftUI

/// A round icon button that lights up under the pointer.
struct IconButton: View {
    let label: String
    let symbol: String
    var size: CGFloat = 13
    var opacity: Double = 1
    let action: () -> Void

    var body: some View {
        Button(label, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(.white.opacity(opacity))
            .buttonStyle(HoverCircleStyle(diameter: size + 14))
    }
}

private struct HoverCircleStyle: ButtonStyle {
    let diameter: CGFloat
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: diameter, height: diameter)
            .background(.white.opacity(isHovered ? 0.15 : 0), in: .circle)
            .contentShape(.circle)
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}

/// What a page shows when it has nothing to list.
struct EmptyPage: View {
    let symbol: String
    let title: String
    let hint: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.4))
                .padding(.bottom, 4)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Text(hint)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
