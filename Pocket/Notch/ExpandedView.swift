import SwiftUI

/// The open notch: tabs and volume on each side of the camera, and the chosen page below it.
struct ExpandedView: View {
    let model: NotchModel

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 24)
                .frame(height: model.geometry.notchSize.height)
            page
                .padding(.horizontal, 28)
        }
        .frame(width: NotchGeometry.openWidth)
        .foregroundStyle(.white)
    }

    private var header: some View {
        HStack {
            TabBar(model: model)
            Spacer()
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
                AgentDetailView(session: session, agents: model.services.agents) { model.openedSessionID = nil }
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
            HStack(spacing: 2) {
                ForEach(model.tabs) { tab in
                    TabButton(tab: tab, isSelected: tab == model.tab) { model.pick(tab) }
                }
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
                .labelStyle(.titleAndIcon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(isSelected || isHovered ? 1 : 0.5))
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(.white.opacity(isSelected ? 0.16 : 0), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
