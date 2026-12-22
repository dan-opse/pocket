import Foundation

/// A control button press, in the adapter's command-line form.
nonisolated enum AdapterCommand {
    case togglePlay, next, previous
    case seek(TimeInterval)
    case shuffle(Bool)
    case repeatMode(Track.RepeatMode)

    var arguments: [String] {
        switch self {
        case .togglePlay: ["send", "2"]
        case .next: ["send", "4"]
        case .previous: ["send", "5"]
        case .seek(let seconds): ["seek", String(Int(max(seconds, 0) * 1_000_000))]
        case .shuffle(let on): ["shuffle", on ? "3" : "1"]
        case .repeatMode(let mode): ["repeat", String(mode.rawValue)]
        }
    }
}

/// Runs the bundled mediaremote-adapter script. macOS only lets Apple's own programs
/// see what is playing, and /usr/bin/perl is one of them.
final class AdapterProcess {
    /// Raw output of the `stream` command. Ends when the process does.
    let output: AsyncStream<Data>

    private let process = Process()
    /// Nothing is ever written here. It closes when Pocket dies, however it dies.
    private let lifeline = Pipe()

    /// Stops the adapter once Pocket is gone. The shell starts a background watcher that
    /// waits for the lifeline to close, then turns itself into the adapter (same pid).
    private static let watchdog = """
        exec 3<&0
        (read -r _ <&3; kill -9 $$) >/dev/null 2>&1 &
        exec "$@" 3<&-
        """

    /// Starts the long-running `stream` command.
    init() throws {
        let pipe = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", Self.watchdog, "pocket-adapter", "/usr/bin/perl"]
            + Self.arguments(["stream", "--micros", "--debounce=100"])
        process.standardInput = lifeline
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        let (output, continuation) = AsyncStream.makeStream(of: Data.self)
        self.output = output
        try process.run()

        // Called on a background queue each time there is something to read.
        pipe.fileHandleForReading.readabilityHandler = { @Sendable handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                try? handle.close()
                continuation.finish()
            } else {
                continuation.yield(chunk)
            }
        }
    }

    func stop() {
        // Forced, because the adapter ignores a polite stop that arrives while it is starting up.
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        try? lifeline.fileHandleForWriting.close()
    }

    /// Sends one command in its own short-lived process.
    static func send(_ command: AdapterCommand) {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/perl")
        process.arguments = arguments(command.arguments)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    /// The script and framework paths, followed by the command.
    private static func arguments(_ command: [String]) -> [String] {
        let folder = Bundle.main.resourceURL!.appending(path: "mediaremote-adapter")
        return [
            folder.appending(path: "mediaremote-adapter.pl").path,
            folder.appending(path: "MediaRemoteAdapter.framework").path,
        ] + command
    }
}

/// Cuts a byte stream into lines. A read can end halfway through a line, so the
/// unfinished part waits here for the rest.
nonisolated struct LineSplitter {
    private var pending = Data()

    mutating func add(_ chunk: Data) -> [Data] {
        var parts = chunk.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        let unfinished = parts.removeLast()
        guard !parts.isEmpty else {
            pending.append(unfinished)
            return []
        }
        parts[0] = pending + parts[0]
        pending = Data(unfinished)
        return parts.filter { !$0.isEmpty }.map { Data($0) }
    }
}
