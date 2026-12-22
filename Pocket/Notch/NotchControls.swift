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

/// A thin bar that can be clicked or dragged. It grows a little under the pointer.
struct ThinSlider: View {
    /// How much is filled, from 0 to 1.
    let fraction: Double
    let onDrag: (Double) -> Void
    let onRelease: () -> Void
    @State private var isHovered = false
    @State private var isDragging = false

    var body: some View {
        GeometryReader { box in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Rectangle().fill(.white.opacity(0.9))
                    .frame(width: box.size.width * fraction)
            }
            .clipShape(.capsule)
            .frame(height: isHovered || isDragging ? 7 : 5)
            // The bar is thin, but the whole height can be grabbed.
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(drag(width: box.size.width))
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged {
                isDragging = true
                onDrag(min(max($0.location.x / width, 0), 1))
            }
            .onEnded { _ in
                isDragging = false
                onRelease()
            }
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
