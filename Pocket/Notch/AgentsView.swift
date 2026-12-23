import SwiftUI

/// The Agents page: one row per session, most urgent first. Click a row to see more and answer.
struct AgentsView: View {
    let sessions: [AgentSession]
    let agents: AgentMonitor
    let open: (AgentSession) -> Void

    private static let rowHeight: CGFloat = 32
    private static let padding: CGFloat = 8
    /// How far a row's highlight reaches past the text on each side.
    fileprivate static let highlightInset: CGFloat = 10

    /// Same height as Music for a few sessions, then it grows, and past the limit it scrolls.
    static func height(for count: Int) -> CGFloat {
        let needed = CGFloat(count) * rowHeight + padding * 2
        return min(max(needed, MusicView.height), NotchGeometry.maxContentHeight)
    }

    var body: some View {
        Group {
            if sessions.isEmpty {
                EmptyPage(
                    symbol: "terminal", title: "No agents running",
                    hint: "Start Claude, Codex or another agent and it will show up here."
                )
            } else {
                list
            }
        }
        .frame(height: Self.height(for: sessions.count))
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(sessions) { session in
                    AgentRow(session: session, agents: agents) { open(session) }
                        .frame(height: Self.rowHeight)
                }
            }
            .padding(.vertical, Self.padding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.never)
        .mask { bottomFade }
        // The list cuts off whatever is outside it, so it has to be as wide as the highlights.
        .padding(.horizontal, -Self.highlightInset)
    }

    /// Softens the row that is cut off when there is more to scroll to.
    private var bottomFade: some View {
        VStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 24)
        }
    }
}

/// One session: who, where, what it is doing, and buttons to go to it or hide it.
private struct AgentRow: View {
    let session: AgentSession
    let agents: AgentMonitor
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 2) {
            Button(action: open) {
                description.contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 6)
            IconButton(label: "Go to \(session.displayName)", symbol: "arrow.up.forward.app", size: 11, opacity: 0.6) {
                Task { try? await agents.show(session) }
            }
            dismissButton
        }
        .padding(.leading, AgentsView.highlightInset)
        .padding(.trailing, 4)
        .frame(maxHeight: .infinity)
        .background(.white.opacity(isHovered ? 0.08 : 0), in: .rect(cornerRadius: 10))
        .onHover { isHovered = $0 }
        .font(.system(size: 12))
        .lineLimit(1)
    }

    private var description: some View {
        HStack(spacing: 8) {
            AgentIcon(kind: session.kind)
            Text(session.displayName)
                .fontWeight(.semibold)
                .layoutPriority(1)
            Text(session.subtitle)
                .foregroundStyle(.white.opacity(0.5))
            Spacer(minLength: 12)
            Text(session.state.label)
                .fontWeight(.medium)
                .foregroundStyle(session.state.tint)
                .fixedSize()
                .layoutPriority(2)
        }
    }

    /// Rows without the button keep its space, so the state labels line up.
    @ViewBuilder private var dismissButton: some View {
        if session.state.canBeDismissed {
            IconButton(label: "Dismiss \(session.displayName)", symbol: "xmark", size: 9, opacity: 0.6) { agents.dismiss(session) }
        } else {
            Color.clear.frame(width: 23, height: 23)
        }
    }
}
