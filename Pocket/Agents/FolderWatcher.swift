import Foundation

/// Calls back whenever something in a folder is added, replaced or deleted. Uses no power while nothing happens.
final class FolderWatcher {
    private let source: DispatchSourceFileSystemObject

    /// Nil if the folder can't be opened.
    init?(_ folder: URL, onChange: @escaping @Sendable () -> Void) {
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .global(qos: .utility))
        source.setEventHandler(handler: DispatchWorkItem(block: onChange))
        source.setCancelHandler(handler: DispatchWorkItem { close(descriptor) })
        source.resume()
    }

    deinit { source.cancel() }
}

/// Calls back when a program quits. Like the folder watcher, it costs nothing until then.
final class ExitWatcher {
    private let source: DispatchSourceProcess

    init(_ pid: pid_t, onExit: @escaping @Sendable () -> Void) {
        source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .global(qos: .utility))
        source.setEventHandler(handler: DispatchWorkItem(block: onExit))
        source.resume()
    }

    deinit { source.cancel() }
}
