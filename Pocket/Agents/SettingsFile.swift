import Foundation

enum HookError: LocalizedError {
    case unreadable(String)
    case unexpectedLayout(String)
    case changedMeanwhile(String)
    case missingFromApp(String)
    case brokenLink(String)

    var errorDescription: String? {
        switch self {
        case .unreadable(let file): "\(file) isn't valid JSON, so Pocket left it alone."
        case .unexpectedLayout(let file): "The hooks in \(file) aren't laid out as expected, so Pocket left them alone."
        case .changedMeanwhile(let file): "\(file) changed while Pocket was editing it. Please try again."
        case .missingFromApp(let file): "\(file) is missing from the Pocket app."
        case .brokenLink(let file): "\(file) links to a file that isn't there, so Pocket left it alone."
        }
    }
}

/// One of an agent's own settings files. Every change is backed up first and saved in one step.
struct SettingsFile {
    let url: URL

    init(_ url: URL) {
        // Some people keep the real file elsewhere and link to it. Edit the real one, keep the link.
        self.url = url.resolvingSymlinksInPath()
    }

    func read() throws -> OrderedJSON { try parse(contents()) }

    /// Saves the result of `change`, or does nothing if it changed nothing.
    func edit(_ change: (inout OrderedJSON) throws -> Void) throws {
        let before = try contents()
        let original = try parse(before)
        var json = original
        try change(&json)
        guard json != original else { return }

        if before != nil { try backUp() }
        try save(Data((json.formatted() + "\n").utf8), replacing: before)
    }

    /// A missing file counts as an empty one.
    private func parse(_ data: Data?) throws -> OrderedJSON {
        guard let data else { return .object([]) }
        guard let json = OrderedJSON(data), json.members != nil else { throw HookError.unreadable(url.path) }
        return json
    }

    private func contents() throws -> Data? {
        let files = FileManager.default
        guard files.fileExists(atPath: url.path) else {
            // Saving here would replace the link itself. The real file may be on a disk that isn't connected.
            if (try? files.destinationOfSymbolicLink(atPath: url.path)) != nil { throw HookError.brokenLink(url.path) }
            return nil
        }
        return try Data(contentsOf: url)
    }

    private func backUp() throws {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let backup = url.appendingPathExtension("pocket-backup-\(clock.string(from: .now))")
        try FileManager.default.copyItem(at: url, to: backup)
    }

    /// Writes a new file beside the old one, then swaps it in, so no one ever sees half a file.
    private func save(_ data: Data, replacing before: Data?) throws {
        let files = FileManager.default
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // These files can hold secrets, so the new one has the right permissions from the start.
        let permissions = before == nil ? 0o600 : try files.attributesOfItem(atPath: url.path)[.posixPermissions]

        let temporary = url.appendingPathExtension("pocket-\(UUID().uuidString)")
        defer { try? files.removeItem(at: temporary) }
        guard files.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: permissions as Any])
        else { throw CocoaError(.fileWriteUnknown) }

        guard try contents() == before else { throw HookError.changedMeanwhile(url.path) }
        guard rename(temporary.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}
