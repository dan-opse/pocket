import SwiftUI

/// The logo of the tool an agent runs on, such as Claude or Codex.
struct AgentIcon: View {
    let kind: AgentKind
    var size: CGFloat = 16

    var body: some View {
        Image("Agents/\(kind.rawValue)")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel(kind.name)
    }
}

#Preview {
    HStack {
        ForEach(AgentKind.allCases) { AgentIcon(kind: $0) }
    }
    .padding()
    .background(.black)
}
