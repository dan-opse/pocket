import SwiftUI

/// The open notch: tabs and volume on each side of the camera, and the chosen page below it.
struct ExpandedView: View {
    let model: NotchModel

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: model.geometry.notchSize.height)
            page
                .padding(.horizontal, 28)
        }
        .frame(width: NotchGeometry.openWidth)
        .foregroundStyle(.white)
    }

    /// The camera housing hides whatever is behind it, so each side keeps to its own space.
    private var header: some View {
        HStack(spacing: 0) {
            TabBar(model: model)
                // The selected tab's own padding lines its icon up with the page below.
                .padding(.leading, 16)
                .padding(.trailing, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear
                .frame(width: model.geometry.notchSize.width)
            actions
                .padding(.trailing, 24)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var actions: some View {
        HStack {
            if model.tab == .music { VolumeControl() }
            if model.tab == .agents, let session = model.sessionToAttend {
                PillButton(label: "Go to agent", symbol: "arrow.up.forward") {
                    Task { try? await model.services.agents.show(session) }
                }
                .help(session.displayName)
            }
        }
    }

    @ViewBuilder private var page: some View {
        switch model.tab {
        case .music: MusicView(track: model.track, nowPlaying: model.services.nowPlaying, audio: model.services.audio)
        case .agents:
            if let session = model.openedSession {
                AgentDetailView(session: session, agents: model.services.agents) { model.backToList() }
                    .id(session.id)
            } else {
                AgentsView(sessions: model.sessions, agents: model.services.agents) { model.openedSessionID = $0.id }
            }
        case nil: EmptyView()
        }
    }
}

/// Switches pages. Hidden when only one is turned on, since there is nothing to choose.
private struct TabBar: View {
    let model: NotchModel

    var body: some View {
        if model.tabs.count > 1 {
            // The housing takes up more points when the display is set to More Space. Then only icons fit.
            ViewThatFits(in: .horizontal) {
                buttons.labelStyle(.titleAndIcon)
                buttons.labelStyle(.iconOnly)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            ForEach(model.tabs) { tab in
                TabButton(tab: tab, isSelected: tab == model.tab) { model.pick(tab) }
            }
        }
    }
}

private struct TabButton: View {
    let tab: NotchTab
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Label(tab.title, systemImage: tab.symbol)
                .lineLimit(1)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(isSelected || isHovered ? 1 : 0.5))
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(.white.opacity(isSelected ? 0.16 : 0), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
