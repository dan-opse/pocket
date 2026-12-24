import Foundation

enum HookError: LocalizedError {
    case unreadable(String)
    case unexpectedLayout(String)
    case changedMeanwhile(String)
    case missingFromApp(String)
    case brokenLink(String)

    var errorDescription: String? {
        switch self {
        case .unreadable(let file): "\(file) isn't valid JSON or repeats a key, so Pocket left it alone."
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
    private let isLinked: Bool

    init(_ url: URL) {
        isLinked = (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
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

    func backUp() throws { try FileManager.default.copyItem(at: url, to: backupFile()) }

    private func backupFile() -> URL {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "yyyyMMdd-HHmmss-SSS"
        // The last part keeps two made at the same moment apart.
        return url.appendingPathExtension("pocket-backup-\(clock.string(from: .now))-\(UUID().uuidString.prefix(4))")
    }

    /// Writes a new file beside the old one, then swaps it in, so no one ever sees half a file.
    private func save(_ data: Data, replacing before: Data?) throws {
        let files = FileManager.default
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // These files can hold secrets, so the new one has the right permissions from the start.
        let permissions = before == nil ? 0o600 : try files.attributesOfItem(atPath: url.path)[.posixPermissions]

        let temporary = temporaryFile()
        var isOurs = true
        defer { if isOurs { try? files.removeItem(at: temporary) } }
        guard files.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: permissions as Any])
        else { throw CocoaError(.fileWriteUnknown) }

        guard try contents() == before else { throw HookError.changedMeanwhile(url.path) }
        guard let before else {
            // Fails if someone else made the file in the meantime.
            guard renamex_np(temporary.path, url.path, UInt32(RENAME_EXCL)) == 0 else { throw HookError.changedMeanwhile(url.path) }
            return
        }
        // Trades places with the old file, so a change made after the check above isn't lost: it is now in `temporary`.
        guard renamex_np(temporary.path, url.path, UInt32(RENAME_SWAP)) == 0 else { throw CocoaError(.fileWriteUnknown) }
        guard (try? Data(contentsOf: temporary)) == before else {
            _ = renamex_np(temporary.path, url.path, UInt32(RENAME_SWAP))
            // Only delete what Pocket wrote. Anything else stays beside the settings.
            isOurs = (try? Data(contentsOf: temporary)) == data
            throw HookError.changedMeanwhile(url.path)
        }
        // Keep the old file itself as the backup, not a copy. A program that still has it open then writes there,
        // and not into a deleted file.
        isOurs = false
        _ = renamex_np(temporary.path, backupFile().path, UInt32(RENAME_EXCL))
    }

    /// Takes the file away if nothing is left in it. It becomes a backup, for the same reason as above.
    /// A linked file stays, or the link would lead nowhere.
    func removeIfEmpty() throws {
        guard !isLinked else { return }
        guard try contents() != nil, try read() == .object([]) else { return }
        let backup = backupFile()
        guard renamex_np(url.path, backup.path, UInt32(RENAME_EXCL)) == 0 else { throw CocoaError(.fileWriteUnknown) }
        guard (try? parse(try Data(contentsOf: backup))) == .object([]) else {
            // If there is a new file by now, both are kept.
            _ = renamex_np(backup.path, url.path, UInt32(RENAME_EXCL))
            throw HookError.changedMeanwhile(url.path)
        }
    }

    private func temporaryFile() -> URL { url.appendingPathExtension("pocket-\(UUID().uuidString)") }
}
