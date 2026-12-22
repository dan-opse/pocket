import Darwin
import Foundation

/// Asks macOS directly about running programs, which is far cheaper than running `ps`.
nonisolated enum ProcessList {
    struct Entry {
        var pid: pid_t
        var parent: pid_t
        var hasTerminal: Bool
        var startedAt: Date

        init(_ info: kinfo_proc) {
            pid = info.kp_proc.p_pid
            parent = info.kp_eproc.e_ppid
            // macOS uses -1 for "no terminal".
            hasTerminal = info.kp_eproc.e_tdev != -1
            let start = info.kp_proc.p_starttime
            startedAt = Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
        }
    }

    /// Every program this user is running.
    static func all() -> [Entry] { entries([CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(getuid())]) }

    /// Nil if the program has quit.
    static func entry(for pid: pid_t) -> Entry? {
        entries([CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]).first
    }

    /// The command that started a program, split into words.
    static func arguments(of pid: pid_t) -> [String] {
        // The reply is: the word count (4 bytes), the program's path, some zeros, then each word ending in a zero.
        let reply: [UInt8] = read([CTL_KERN, KERN_PROCARGS2, pid], filler: 0)
        guard reply.count > 4 else { return [] }
        let count = reply.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        let afterPath = reply.dropFirst(4).drop { $0 != 0 }.drop { $0 == 0 }
        // The environment follows, and may hold secrets, so stop at the last word.
        return afterPath.split(separator: 0, maxSplits: count, omittingEmptySubsequences: false)
            .prefix(count)
            .map { String(decoding: $0, as: UTF8.self) }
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
