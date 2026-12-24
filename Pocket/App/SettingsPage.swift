import SwiftUI

/// The pages in the Settings sidebar.
enum SettingsPage: CaseIterable, Identifiable {
    case general, music, agents

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .music: "Music"
        case .agents: "Agents"
        }
    }

    var summary: String {
        switch self {
        case .general: "Choose where Pocket appears, how it looks and when it starts."
        case .music: "See what is playing and control it from the notch."
        case .agents: "Follow your AI coding agents and answer them from the notch."
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .music: "music.note"
        case .agents: "terminal.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .music: .pink
        case .agents: .indigo
        }
    }
}

/// A white symbol on a coloured tile, like the ones in System Settings.
struct SettingsIcon: View {
    let page: SettingsPage
    let size: CGFloat

    var body: some View {
        Image(systemName: page.symbol)
            .font(.system(size: size * 0.58, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(page.color.gradient, in: .rect(cornerRadius: size * 0.26))
            .accessibilityHidden(true)
    }
}

/// The card at the top of a page that says what the page is for.
struct SettingsHeader: View {
    let page: SettingsPage

    var body: some View {
        VStack(spacing: 6) {
            SettingsIcon(page: page, size: 52)
                .padding(.bottom, 2)
            Text(page.title)
                .font(.title2.bold())
            Text(page.summary)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}
