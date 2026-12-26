import Foundation

/// What Claude Code itself keeps about an open session, in ~/.claude/sessions/<process id>.json.
/// Its layout isn't documented, so every value may be missing and Pocket must work without it.
nonisolated struct ClaudeSessionFile: Decodable {
    var name: String?
    var sessionId: String?
    /// "idle", "busy", or "waiting" when a question is on screen.
    var status: String?
    /// What started it, such as "cli", "orca" or "claude-vscode".
    var entrypoint: String?
    /// The folder it was started in.
    var cwd: String?

    static func read(pid: pid_t) -> ClaudeSessionFile? {
        let file = URL.homeDirectory.appending(path: ".claude/sessions/\(pid).json")
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(ClaudeSessionFile.self, from: data)
    }
}

/// The last thing you said to Claude and the last thing it said back.
/// Read from Claude's own chat file while you look at it. Pocket keeps no copy.
nonisolated struct ChatPreview: Equatable, Sendable {
    var prompt: String?
    var reply: String?

    @concurrent static func read(pid: pid_t) async -> ChatPreview? {
        guard let id = ClaudeSessionFile.read(pid: pid)?.sessionId, UUID(uuidString: id) != nil else { return nil }
        let projects = URL.homeDirectory.appending(path: ".claude/projects")
        let folders = (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        let file = folders.map { $0.appending(path: "\(id).jsonl") }.first { FileManager.default.fileExists(atPath: $0.path) }
        return file.flatMap(preview)
    }

    /// Chats grow to many megabytes, so this reads only the end.
    private static func preview(of file: URL) -> ChatPreview? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size - min(size, 1_000_000))
        guard let data = try? handle.readToEnd() else { return nil }

        var preview = ChatPreview()
        for line in data.split(separator: UInt8(ascii: "\n")).reversed() {
            guard preview.prompt == nil || preview.reply == nil else { break }
            guard let entry = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            switch entry["type"] as? String {
            case "last-prompt" where preview.prompt == nil:
                preview.prompt = entry["lastPrompt"] as? String
            case "assistant" where preview.reply == nil && entry["isSidechain"] as? Bool != true:
                preview.reply = text(of: entry)
            default:
                break
            }
        }
        return preview
    }

    private static func text(of entry: [String: Any]) -> String? {
        let parts = (entry["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
        let text = parts.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n\n")
        return text.isEmpty ? nil : text
    }
}
