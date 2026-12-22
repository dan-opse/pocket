// Adapted from Isle (MIT, (c) 2026 Matthew Hamilton). See Vendor/isle-LICENSE.txt
import SwiftUI

/// Draws the black shape at its current size, with the closed or open content inside.
struct NotchRootView: View {
    let model: NotchModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = NotchShape(isOpen: model.isOpen)
        let layout = model.layout

        shape
            .fill(.black)
            .overlay(alignment: .top) { content }
            .clipShape(shape)
            .frame(width: layout.size.width, height: layout.size.height)
            .offset(x: layout.xOffset)
            .animation(animation, value: layout)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
            // The notch is always black, so its content is always drawn for dark mode.
            .environment(\.colorScheme, .dark)
    }

    /// The open content waits for the shape to grow a little before it fades in.
    @ViewBuilder private var content: some View {
        if model.isOpen {
            ExpandedView(model: model)
                .transition(.asymmetric(
                    insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1)),
                    removal: .opacity.animation(.easeOut(duration: 0.1))
                ))
        } else {
            CollapsedView(model: model)
                .transition(.opacity.animation(.easeOut(duration: 0.15)))
        }
    }

    private var animation: Animation {
        if reduceMotion { return .easeOut(duration: 0.15) }
        return model.isOpen ? .spring(duration: 0.4, bounce: 0.22) : .spring(duration: 0.35, bounce: 0)
    }
}
