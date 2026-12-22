import SwiftUI

/// The Agents page: one row per session, most urgent first.
struct AgentsView: View {
    let sessions: [AgentSession]
    let dismiss: (AgentSession) -> Void

    private static let rowHeight: CGFloat = 32
    private static let padding: CGFloat = 8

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
                    AgentRow(session: session) { dismiss(session) }
                        .frame(height: Self.rowHeight)
                }
            }
            .padding(.vertical, Self.padding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.never)
        .mask { bottomFade }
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

/// One session: who, where, what it is doing, and a button to hide it.
private struct AgentRow: View {
    let session: AgentSession
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            description
                .accessibilityElement(children: .combine)
            dismissButton
        }
        .font(.system(size: 12))
        .lineLimit(1)
    }

    private var description: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(session.kind.color)
                .frame(width: 8, height: 8)
            Text(session.kind.name)
                .fontWeight(.semibold)
            if let project = session.projectName {
                Text(project)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer(minLength: 12)
            if let detail = session.detail {
                Text(detail)
                    .foregroundStyle(.white.opacity(0.45))
                    .truncationMode(.middle)
            }
            Text(session.state.label)
                .fontWeight(.medium)
                .foregroundStyle(session.state.tint)
                .fixedSize()
        }
    }

    /// Rows without the button keep its space, so the state labels line up.
    @ViewBuilder private var dismissButton: some View {
        if session.state.canBeDismissed {
            IconButton(label: "Dismiss \(session.kind.name)", symbol: "xmark", size: 9, opacity: 0.6, action: dismiss)
        } else {
            Color.clear.frame(width: 23, height: 23)
        }
    }
}
