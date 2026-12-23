import Foundation

/// Where one agent keeps its hooks, and which of its events mean which state.
/// Checked against each agent's own documentation in December 2026.
struct HookRecipe {
    struct Event {
        var name: String
        /// Passed to pocket-hook.sh. An AgentState raw value, or "remove".
        var state: String
        /// Only run for this kind of event. Nil means always.
        var matcher: String?
        /// Replaces the recipe's own timeout.
        var timeout: Int?

        init(_ name: String, _ state: String, only matcher: String? = nil, timeout: Int? = nil) {
            self.name = name
            self.state = state
            self.matcher = matcher
            self.timeout = timeout
        }
    }

    /// Path inside the home folder.
    var file: String
    var events: [Event]
    /// How long the agent waits before giving up on the hook. Gemini counts in milliseconds, the rest in seconds.
    var timeout = 5
    /// Cursor lists hooks directly under each event. The others wrap them in groups.
    var isGrouped = true
    /// Keys a brand new file needs.
    var newFileKeys: KeyValuePairs<String, OrderedJSON> = [:]
    /// True when the file is only Pocket's, so removing the hook can delete it.
    var isPocketsOwnFile = false
}

extension HookRecipe {
    /// Tidying a long chat also counts as a session start. Skip that one, since the agent is still working.
    private static let realStarts = "startup|resume|clear|fork"

    /// Nil for agents that don't use a hook settings file.
    static func recipe(for kind: AgentKind) -> HookRecipe? {
        switch kind {
        case .claude: claude
        case .codex: codex
        case .gemini: gemini
        case .grok: grok
        case .cursor: cursor
        case .opencode: nil
        }
    }

    private static let claude = HookRecipe(file: ".claude/settings.json", events: [
        Event("SessionStart", "idle", only: realStarts),
        Event("UserPromptSubmit", "working"),
        Event("PreToolUse", "working"),
        // The hook waits here for an answer from the notch. Claude shows its own question at the same time.
        Event("PermissionRequest", "needs_approval", timeout: 3600),
        // Claude asks for network access without a PermissionRequest. This one comes after about 6 seconds.
        Event("Notification", "needs_approval", only: "permission_prompt"),
        Event("PostToolUse", "working"),
        Event("PostToolUseFailure", "working"),
        // All the tools it ran together have ended, including any you refused.
        Event("PostToolBatch", "working"),
        Event("Stop", "done"),
        Event("StopFailure", "failed"),
        Event("Interrupt", "idle"),
        Event("SessionEnd", "remove"),
    ])

    /// Codex has no failure event, and allows its last two events 3 seconds at most.
    private static let codex = HookRecipe(file: ".codex/hooks.json", events: [
        Event("SessionStart", "idle", only: realStarts),
        Event("UserPromptSubmit", "working"),
        Event("PreToolUse", "working"),
        Event("PermissionRequest", "needs_approval"),
        Event("PostToolUse", "working"),
        Event("Stop", "done"),
        Event("Interrupt", "idle"),
        Event("SessionEnd", "remove"),
    ], timeout: 3)

    /// Gemini has no failure event.
    private static let gemini = HookRecipe(file: ".gemini/settings.json", events: [
        Event("SessionStart", "idle"),
        Event("BeforeAgent", "working"),
        Event("BeforeTool", "working"),
        Event("Notification", "needs_approval", only: "ToolPermission"),
        Event("AfterTool", "working"),
        Event("AfterAgent", "done"),
        Event("SessionEnd", "remove"),
    ], timeout: 5000)

    private static let grok = HookRecipe(file: ".grok/hooks/pocket.json", events: [
        Event("SessionStart", "idle"),
        Event("UserPromptSubmit", "working"),
        Event("PreToolUse", "working"),
        Event("Notification", "needs_approval", only: "permission_prompt"),
        Event("PostToolUse", "working"),
        Event("PostToolUseFailure", "working"),
        Event("Stop", "done"),
        Event("StopFailure", "failed"),
        Event("StopCancelled", "idle"),
        Event("SessionEnd", "remove"),
    ], isPocketsOwnFile: true)

    /// Cursor has no approval event. Its "before a tool" hooks can block the tool, so Pocket stays out of them.
    private static let cursor = HookRecipe(file: ".cursor/hooks.json", events: [
        Event("sessionStart", "idle"),
        Event("beforeSubmitPrompt", "working"),
        Event("postToolUse", "working"),
        Event("postToolUseFailure", "working"),
        Event("stop", "done"),
        Event("sessionEnd", "remove"),
    ], isGrouped: false, newFileKeys: ["version": .number(1)])
}
