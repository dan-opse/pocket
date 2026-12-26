import Foundation

/// The AI coding tools Pocket knows about.
nonisolated enum AgentKind: String, CaseIterable, Codable, Identifiable {
    case claude, codex, gemini, grok, cursor, opencode

    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .grok: "Grok"
        case .cursor: "Cursor"
        case .opencode: "OpenCode"
        }
    }
}

/// What an agent is doing. The raw values are what the hook script writes.
nonisolated enum AgentState: String, Codable {
    case needsApproval = "needs_approval"
    case failed
    case working
    case done
    case idle
    /// The program is open, but it has no hook, so we can't tell more.
    case running

    /// Lower shows first.
    var priority: Int {
        switch self {
        case .needsApproval: 0
        case .failed: 1
        case .working: 2
        case .done: 3
        case .running: 4
        case .idle: 5
        }
    }

    var label: String {
        switch self {
        case .needsApproval: "Needs you"
        case .failed: "Failed"
        case .working: "Working"
        case .done: "Done"
        case .running: "Open"
        case .idle: "Ready"
        }
    }
}

nonisolated struct AgentSession: Identifiable, Equatable {
    var id: String
    var kind: AgentKind
    var state: AgentState
    /// Folder it is working in, as a full path.
    var folder: String?
    /// Short detail, such as the tool in use.
    var detail: String?
    var updatedAt: Date
    var pid: pid_t = 0
    /// When its program started, to tell it from a later one given the same number.
    var startedAt: Date?
    /// Its tab's name in Orca, or the name Claude gave the chat.
    var title: String?
    /// The tab it runs in, if Pocket can reach it.
    var place: AgentPlace?
    /// Whether it runs inside tmux or the like, where a message might not reach it.
    var isNested = false
    /// What it is asking, when Pocket can pass on the answer.
    var request: AgentRequest?

    var displayName: String { title ?? kind.name }
    var projectName: String? { folder.map { ($0 as NSString).lastPathComponent } }

    /// Without a hook Pocket can't tell whether an agent is resting. Claude says so itself, in its session file.
    var canTakeMessages: Bool { kind == .claude || state == .idle || state == .done }
}
