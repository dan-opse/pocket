/// The pages of the open notch. To add one, add a case here:
/// the compiler then points at every switch that needs to know about it.
enum NotchTab: CaseIterable, Identifiable {
    case music, agents

    var id: Self { self }

    var title: String {
        switch self {
        case .music: "Music"
        case .agents: "Agents"
        }
    }

    var symbol: String {
        switch self {
        case .music: "music.note"
        case .agents: "terminal.fill"
        }
    }

    func isEnabled(in settings: AppSettings) -> Bool {
        switch self {
        case .music: settings.showMusic
        case .agents: settings.showAgents
        }
    }
}
