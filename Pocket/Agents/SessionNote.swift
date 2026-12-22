import Foundation

/// What pocket-hook.sh last wrote about one session.
nonisolated struct SessionNote: Equatable, Sendable {
    /// The file's name without its ending, such as "claude-1234".
    var id: String
    var kind: AgentKind
    var state: AgentState
    var folder: String?
    var detail: String?
    var pid: pid_t
    var updatedAt: Date

    /// Reads every note, and deletes the ones whose agent has quit.
    static func readAll(in directory: URL) -> [SessionNote] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { file in
            guard let note = SessionNote(file: file) else { return nil }
            if note.isAgentRunning { return note }
            try? FileManager.default.removeItem(at: file)
            return nil
        }
    }

    /// Nil if the file isn't one of ours or can't be read.
    init?(file: URL) {
        struct Contents: Decodable {
            var state: AgentState
            var folder: String
            var detail: String
            var pid: pid_t
            var updated: TimeInterval
        }
        id = file.deletingPathExtension().lastPathComponent
        guard let kind = AgentKind(rawValue: String(id.prefix { $0 != "-" })),
              let data = try? Data(contentsOf: file),
              let contents = try? JSONDecoder().decode(Contents.self, from: data)
        else { return nil }
        self.kind = kind
        state = contents.state
        folder = contents.folder.isEmpty ? nil : contents.folder
        detail = contents.detail.isEmpty ? nil : contents.detail
        pid = contents.pid
        updatedAt = Date(timeIntervalSince1970: contents.updated)
    }

    /// macOS reuses process ids, so a program that started after the note isn't the one that wrote it.
    private var isAgentRunning: Bool {
        guard let process = ProcessList.entry(for: pid) else { return false }
        return process.startedAt < updatedAt.addingTimeInterval(1)
    }
}
