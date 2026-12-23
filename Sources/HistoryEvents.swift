import CoreServices
import Foundation

/// FSEvents batches writes from active providers without waking Quindeo to stat
/// every transcript. A full refresh also repairs the index after dropped events.
final class HistoryEvents {
    private var stream: FSEventStreamRef?

    init(base: String = home, accounts: [Account] = [], receive: @escaping ([String]?) -> Void) {
        let base = URL(fileURLWithPath:base).resolvingSymlinksInPath().path
        let roots = ([base + "/.codex", base + "/.claude", base + "/.local/share"] + accounts.map { URL(fileURLWithPath:$0.folder).resolvingSymlinksInPath().path })
            .filter { FileManager.default.fileExists(atPath: $0) }
        guard !roots.isEmpty else { return }

        let handler = Handler(receive)
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(handler).toOpaque(),
            retain: { pointer in
                guard let pointer else { return nil }
                _ = Unmanaged<Handler>.fromOpaque(pointer).retain()
                return pointer
            },
            release: { pointer in
                if let pointer { Unmanaged<Handler>.fromOpaque(pointer).release() }
            },
            copyDescription: nil
        )
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes |
                                             kFSEventStreamCreateFlagFileEvents |
                                             kFSEventStreamCreateFlagWatchRoot)
        stream = FSEventStreamCreate(nil, { _, context, count, paths, flags, _ in
            guard let context else { return }
            let handler = Unmanaged<Handler>.fromOpaque(context).takeUnretainedValue()
            let entries = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as NSArray
            let needsRescan = UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged)
            guard !(0..<count).contains(where: { flags[$0] & needsRescan != 0 }) else {
                handler.receive(nil)
                return
            }
            let changed = (0..<count).compactMap { index -> String? in
                let path = entries[index] as? String
                // Directory renames can move whole transcript trees at once.
                if flags[index] & UInt32(kFSEventStreamEventFlagItemIsDir) != 0,
                   flags[index] & UInt32(kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemRemoved) == 0 {
                    return nil
                }
                return path
            }
            if !changed.isEmpty { handler.receive(changed) }
        }, &context, roots as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 2,
            flags)
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            if !FSEventStreamStart(stream) { stop() }
        }
    }

    var running: Bool { stream != nil }

    private func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    deinit { stop() }

    private final class Handler {
        let receive: ([String]?) -> Void
        init(_ receive: @escaping ([String]?) -> Void) { self.receive = receive }
    }
}
