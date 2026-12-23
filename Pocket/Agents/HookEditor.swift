import Foundation

/// Adds or removes Pocket's entries in an agent's hook settings, leaving everyone else's where they are.
struct HookEditor {
    let recipe: HookRecipe
    let kind: AgentKind
    /// Full path of the installed pocket-hook.sh.
    let script: String

    func isInstalled(in settings: OrderedJSON) -> Bool {
        recipe.events.allSatisfy { event in
            settings["hooks"]?[event.name]?.items?.contains(where: entry(for: event).means) == true
        }
    }

    /// Returns false if the hooks aren't laid out in a way Pocket understands.
    func add(to settings: inout OrderedJSON) -> Bool {
        guard hasExpectedLayout(settings) else { return false }
        if settings.members?.isEmpty == true {
            for (key, value) in recipe.newFileKeys { settings[key] = value }
        }
        var hooks = settings["hooks"] ?? .object([])
        for event in recipe.events {
            let entry = entry(for: event)
            let current = hooks[event.name]?.items ?? []
            // Leave a correct entry in place. Codex remembers which hooks you trust by their position.
            if !current.contains(where: entry.means) {
                hooks[event.name] = .array(current.compactMap(withoutPocket) + [entry])
            }
        }
        settings["hooks"] = hooks
        return true
    }

    func remove(from settings: inout OrderedJSON) -> Bool {
        guard hasExpectedLayout(settings) else { return false }
        guard var hooks = settings["hooks"] else { return true }
        for member in hooks.members ?? [] {
            guard let current = member.value.items, let name = OrderedJSON.raw(member.rawKey).text else { continue }
            let kept = current.compactMap(withoutPocket)
            guard kept != current else { continue }
            hooks[name] = kept.isEmpty ? nil : .array(kept)
        }
        guard hooks != settings["hooks"] else { return true }
        settings["hooks"] = hooks.members?.isEmpty == true ? nil : hooks
        return true
    }

    private func hasExpectedLayout(_ settings: OrderedJSON) -> Bool {
        guard let hooks = settings["hooks"] else { return true }
        return hooks.members != nil && recipe.events.allSatisfy { hooks[$0.name] == nil || hooks[$0.name]?.items != nil }
    }

    private func entry(for event: HookRecipe.Event) -> OrderedJSON {
        let command = OrderedJSON.string(commandStart + event.state)
        let timeout = OrderedJSON.number(event.timeout ?? recipe.timeout)
        guard recipe.isGrouped else { return .object(["command": command, "timeout": timeout]) }

        let hooks = OrderedJSON.array([.object(["type": .string("command"), "command": command, "timeout": timeout])])
        guard let matcher = event.matcher else { return .object(["hooks": hooks]) }
        return .object(["matcher": .string(matcher), "hooks": hooks])
    }

    /// What follows the home folder in every command Pocket writes. After it comes a state.
    private var commandMiddle: String { "/.pocket/bin/pocket-hook.sh' \(kind.rawValue) " }

    private var commandStart: String {
        // Quoted, in case the home folder's name has a space or quote in it.
        let quotedScript = "'" + script.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "\(quotedScript) \(kind.rawValue) "
    }

    /// The entry minus Pocket's hook, or nil if nothing else was in it.
    private func withoutPocket(_ entry: OrderedJSON) -> OrderedJSON? {
        if isPocket(entry) { return nil }
        guard let hooks = entry["hooks"]?.items, hooks.contains(where: isPocket) else { return entry }
        let others = hooks.filter { !isPocket($0) }
        guard !others.isEmpty else { return nil }
        var trimmed = entry
        trimmed["hooks"] = .array(others)
        return trimmed
    }

    /// Matches the whole command, so a hook of your own that only mentions the script is left alone.
    private func isPocket(_ hook: OrderedJSON) -> Bool {
        guard let command = hook["command"]?.text, command.hasPrefix("'/"),
              let middle = command.range(of: commandMiddle)
        else { return false }
        // Any home folder, as settings can be moved to a new Mac. But only one quoted path, and no other command.
        let home = command[..<middle.lowerBound].dropFirst().replacingOccurrences(of: "'\\''", with: "")
        // Any state, not just today's, so hooks from an older version of Pocket are found too.
        let state = command[middle.upperBound...]
        return !home.contains("'") && !state.isEmpty && state.allSatisfy { $0.isLetter || $0 == "_" }
    }
}
