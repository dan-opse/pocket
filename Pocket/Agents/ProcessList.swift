import Darwin
import Foundation

/// Asks macOS directly about running programs, which is far cheaper than running `ps`.
nonisolated enum ProcessList {
    struct Entry {
        var pid: pid_t
        var parent: pid_t
        /// The terminal it runs in. Programs in the same one share this number.
        var terminalDevice: dev_t
        var hasTerminal: Bool
        var startedAt: Date
        /// The program's short name. It changes when a shell hands its process over to another program.
        var name: String
        /// Paused, such as with Control-Z.
        var isStopped: Bool
        /// Whether what is typed in its terminal goes to it, and not to the shell or another program.
        var isInFront: Bool

        /// Its terminal as a file, such as /dev/ttys004.
        var terminalPath: String? {
            var name = [CChar](repeating: 0, count: 128)
            guard hasTerminal, devname_r(terminalDevice, S_IFCHR, &name, Int32(name.count)) != nil else { return nil }
            return "/dev/" + String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
        }

        init(_ info: kinfo_proc) {
            pid = info.kp_proc.p_pid
            parent = info.kp_eproc.e_ppid
            // macOS uses -1 for "no terminal".
            terminalDevice = info.kp_eproc.e_tdev
            hasTerminal = info.kp_eproc.e_tdev != -1
            isStopped = info.kp_proc.p_stat == SSTOP
            isInFront = hasTerminal && info.kp_eproc.e_tpgid == info.kp_eproc.e_pgid
            let start = info.kp_proc.p_starttime
            startedAt = Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
            name = withUnsafeBytes(of: info.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
    }

    /// Every program this user is running.
    static func all() -> [Entry] { entries([CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(getuid())]) }

    /// Nil if the program has quit.
    static func entry(for pid: pid_t) -> Entry? {
        entries([CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]).first
    }

    /// The program that opened the terminal this one runs in, such as a terminal app or tmux.
    static func terminalOwner(of process: Entry) -> Entry? {
        guard process.hasTerminal else { return nil }
        var current = process
        // The limit guards against a loop, since programs can come and go while we look.
        for _ in 0..<50 {
            guard let parent = entry(for: current.parent) else { return nil }
            // The first one outside the terminal is the program that opened it.
            if parent.terminalDevice != process.terminalDevice { return parent }
            current = parent
        }
        return nil
    }

    /// The command that started a program, split into words.
    static func arguments(of pid: pid_t) -> [String] {
        // The environment follows, and may hold secrets, so stop at the last word.
        let (count, words) = startInfo(of: pid)
        return words.prefix(count).map { String(decoding: $0, as: UTF8.self) }
    }

    /// One named setting a program was started with. The rest may hold secrets, so they are never decoded.
    static func environmentValue(_ name: String, of pid: pid_t) -> String? {
        let (count, words) = startInfo(of: pid)
        let start = Array("\(name)=".utf8)
        return words.dropFirst(count).first { $0.starts(with: start) }
            .map { String(decoding: $0.dropFirst(start.count), as: UTF8.self) }
    }

    /// The command's words, how many there are, and after them the environment.
    private static func startInfo(of pid: pid_t) -> (count: Int, words: [ArraySlice<UInt8>]) {
        // The reply is: the word count (4 bytes), the program's path, some zeros, then each word ending in a zero.
        let reply: [UInt8] = read([CTL_KERN, KERN_PROCARGS2, pid], filler: 0)
        guard reply.count > 4 else { return (0, []) }
        let count = reply.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        let afterPath = reply.dropFirst(4).drop { $0 != 0 }.drop { $0 == 0 }
        return (count, afterPath.split(separator: 0, omittingEmptySubsequences: false))
    }

    /// Where a program's own file is.
    static func path(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }

    /// The folder a program is working in.
    static func folder(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty ? nil : path
    }

    private static func entries(_ question: [Int32]) -> [Entry] {
        read(question, filler: kinfo_proc()).map(Entry.init)
    }

    /// Asks once for the size of the answer, then again for the answer itself.
    private static func read<Item>(_ question: [Int32], filler: Item) -> [Item] {
        var question = question
        var size = 0
        guard sysctl(&question, UInt32(question.count), nil, &size, nil, 0) == 0 else { return [] }
        let stride = MemoryLayout<Item>.stride
        // A little spare room, in case more programs start between the two questions.
        var items = [Item](repeating: filler, count: size / stride + 16)
        size = items.count * stride
        let failed = items.withUnsafeMutableBytes { sysctl(&question, UInt32(question.count), $0.baseAddress, &size, nil, 0) }
        guard failed == 0 else { return [] }
        return Array(items.prefix(size / stride))
    }
}
