import Foundation

/// Something Claude is asking right now: a permission, or a question with choices.
/// pocket-hook.sh leaves it in ~/.pocket/requests and waits there for the answer.
nonisolated struct AgentRequest: Equatable, Identifiable, Sendable {
    struct Question: Equatable, Sendable {
        var text: String
        var choices: [Choice]
        var allowsSeveral: Bool
    }

    struct Choice: Equatable, Sendable {
        var label: String
        var explanation: String
    }

    enum Answer {
        case allow
        case deny
        /// The answer to each question, by the question's text.
        case replies([String: String])
    }

    /// The file's name without its ending. The session's id comes first and the waiting script's process id last,
    /// with dots between the parts.
    var id: String
    var tool: String
    /// The plan Claude wants a yes to, in Markdown. Nil for anything else.
    var plan: String?
    /// Everything else the tool was given, so nothing is hidden from the person allowing it.
    var details: String
    /// Empty when this is a permission.
    var questions: [Question]

    var sessionID: String { String(id.prefix { $0 != "." }) }

    /// Reads every open request, oldest first, and deletes what scripts that were stopped left behind.
    static func readAll(in folder: URL) -> [AgentRequest] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.creationDateKey, .isRegularFileKey], options: .skipsHiddenFiles
        )) ?? []
        let requests = files.compactMap { file -> (AgentRequest, Date)? in
            // Anything else in here isn't Pocket's, so it is never touched.
            guard isFromScript(file) else { return nil }
            // The question, the same while it is being written, and your answer.
            guard ["json", "new", "answer"].contains(file.pathExtension) else {
                removeIfForgotten(file)
                return nil
            }
            guard isScriptWaiting(file.deletingPathExtension().lastPathComponent) else {
                try? FileManager.default.removeItem(at: file)
                return nil
            }
            guard file.pathExtension == "json", let request = AgentRequest(file: file) else { return nil }
            return (request, (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now)
        }
        return requests.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// True for a plain file named the way the script does it: claude-<session>.<helper agent>.<checksum>.<process id>
    private static func isFromScript(_ file: URL) -> Bool {
        let parts = file.deletingPathExtension().lastPathComponent.split(separator: ".", omittingEmptySubsequences: false)
        // A count of requests left is about several processes, so its name has none.
        return parts.count == (file.pathExtension == "left" ? 3 : 4) && parts[0].hasPrefix("claude-")
            && parts[2...].allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }
            // False for folders and links.
            && (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    /// The script marks requests answered here, and clears the marks itself unless its agent was stopped by force.
    private static func removeIfForgotten(_ file: URL) {
        guard ["passed", "left"].contains(file.pathExtension),
              let made = try? file.resourceValues(forKeys: [.creationDateKey]).creationDate,
              made.timeIntervalSinceNow < -86_400
        else { return }
        try? FileManager.default.removeItem(at: file)
    }

    init?(file: URL) {
        guard let event = Self.event(in: file),
              let tool = event["tool_name"] as? String,
              let input = event["tool_input"] as? [String: Any]
        else { return nil }
        id = file.deletingPathExtension().lastPathComponent
        self.tool = tool
        plan = tool == "ExitPlanMode" ? input["plan"] as? String : nil
        details = Self.describe(plan == nil ? input : input.filter { $0.key != "plan" })
        questions = tool == "AskUserQuestion" ? Self.questions(in: input) : []
        // Questions in a layout Pocket doesn't know are left to the terminal.
        if tool == "AskUserQuestion", questions.isEmpty { return nil }
    }

    /// Writes the reply that the script passes on to Claude.
    func send(_ answer: Answer, in folder: URL) throws {
        guard Self.isScriptWaiting(id), let event = Self.event(in: folder.appending(path: "\(id).json")) else {
            throw AgentError.noLongerWaiting
        }
        var decision: [String: Any]
        switch answer {
        case .allow:
            decision = ["behavior": "allow"]
            // Claude only accepts a yes to a plan if the plan comes back with it.
            if tool == "ExitPlanMode" { decision["updatedInput"] = event["tool_input"] }
        case .deny:
            decision = ["behavior": "deny", "message": "The user said no to this from Pocket, their notch app."]
        case .replies(let replies):
            var input = event["tool_input"] as? [String: Any] ?? [:]
            input["answers"] = replies
            decision = ["behavior": "allow", "updatedInput": input]
        }
        let reply = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        try Self.save(JSONSerialization.data(withJSONObject: reply), as: folder.appending(path: "\(id).answer"))
    }

    /// Written aside for you alone to read, then renamed, so the script never sees half an answer.
    private static func save(_ data: Data, as file: URL) throws {
        let temporary = file.deletingPathExtension().appendingPathExtension("new")
        guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]),
              rename(temporary.path, file.path) == 0
        else {
            try? FileManager.default.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    // MARK: - Reading

    private static func isScriptWaiting(_ id: ID) -> Bool {
        guard let pid = id.split(separator: ".").last.flatMap({ pid_t($0) }) else { return false }
        return ProcessList.entry(for: pid) != nil
    }

    private static func event(in file: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// The main thing first (the command, file or address), then the rest by name.
    private static func describe(_ input: [String: Any]) -> String {
        let mainKeys = ["command", "plan", "file_path", "notebook_path", "url"]
        let main = mainKeys.first { input[$0] is String }
        let rest = input.keys.filter { $0 != main }.sorted().map { "\($0): \(text(input[$0]))" }
        return ([main.map { text(input[$0]) }].compactMap { $0 } + rest).joined(separator: "\n")
    }

    private static func text(_ value: Any?) -> String {
        if let text = value as? String { return text }
        guard let value,
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys])
        else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func questions(in input: [String: Any]) -> [Question] {
        let items = input["questions"] as? [[String: Any]] ?? []
        let questions = items.compactMap { item -> Question? in
            guard let text = item["question"] as? String, let options = item["options"] as? [[String: Any]] else { return nil }
            let choices = options.compactMap { option in
                (option["label"] as? String).map { Choice(label: $0, explanation: option["description"] as? String ?? "") }
            }
            return Question(text: text, choices: choices, allowsSeveral: item["multiSelect"] as? Bool ?? false)
        }
        // Never show some of the questions and quietly skip the others.
        return questions.count == items.count ? questions : []
    }
}

nonisolated enum AgentError: LocalizedError {
    case noLongerWaiting
    case busy
    case noTerminal
    case orcaRefused
    case terminalRefused
    case terminalDenied

    var errorDescription: String? {
        switch self {
        case .noLongerWaiting: "This was already answered."
        case .busy: "This agent is busy. Try again when it has finished."
        case .noTerminal: "Pocket couldn't find this agent's window."
        case .orcaRefused: "Orca didn't accept that. Try it in the terminal."
        case .terminalRefused: "Terminal didn't accept that. Try it there."
        case .terminalDenied: "Pocket isn't allowed to control Terminal. Allow it in System Settings, Privacy & Security, Automation."
        }
    }
}
