import CoreServices
import Foundation

/// Folders whose content changed, straight from the file system (FSEvents). With `since` it first replays what
/// happened while the app was closed, then goes on live
public final class ChangeWatcher: @unchecked Sendable {
    public struct Batch: Sendable {
        /// Real paths of folders whose direct content changed
        public var folders: [String] = []
        /// Real paths of folders where anything below may have changed: macOS merged many events into one
        public var wholeFolders: [String] = []
        /// The history could not tell what changed (too old, wrapped, dropped): read everything again
        public var needsFullScan = false
        /// Everything that happened before the app started has been delivered
        public var historyDone = false
        public var lastEvent: UInt64 = 0
    }

    private let root: String
    private let since: UInt64?
    private let latency: Double
    private let handler: @Sendable (Batch) -> Void
    private var stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "io.github.daggerok.ohmybubbles.changes", qos: .utility)

    /// The id of the latest event of the system: what to remember next to a finished scan
    public static var currentEvent: UInt64 { FSEventsGetCurrentEventId() }

    public init(root: String, since: UInt64? = nil, latency: Double = 2, handler: @escaping @Sendable (Batch) -> Void) {
        self.root = root
        self.since = since
        self.latency = latency
        self.handler = handler
    }

    deinit { stop() }

    @discardableResult
    public func start() -> Bool {
        guard stream == nil else { return true }
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, ids in
            guard let info else { return }
            let watcher = Unmanaged<ChangeWatcher>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            let events = (0..<min(count, list.count)).map { (path: list[$0], flags: Int(flags[$0]), id: ids[$0]) }
            watcher.handler(ChangeWatcher.batch(of: events, root: watcher.root))
        }
        let flags = UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault, callback, &context, [root] as CFArray,
            since ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags)
        else { return false }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        return FSEventStreamStart(stream)
    }

    /// What the reported events mean for the picture of `root`
    static func batch(of events: [(path: String, flags: Int, id: UInt64)], root: String) -> Batch {
        var batch = Batch()
        for event in events {
            batch.lastEvent = max(batch.lastEvent, event.id)
            if event.flags & kFSEventStreamEventFlagHistoryDone != 0 {
                batch.historyDone = true
                continue
            }
            if event.flags & (kFSEventStreamEventFlagEventIdsWrapped | kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped) != 0 {
                batch.needsFullScan = true
            }
            if event.flags & kFSEventStreamEventFlagRootChanged != 0 { continue }
            var path = event.path
            while path.count > 1, path.hasSuffix("/") { path.removeLast() }
            if event.flags & kFSEventStreamEventFlagMustScanSubDirs == 0 {
                batch.folders.append(path)
            } else if path == root || path == "/" {
                batch.needsFullScan = true
                batch.folders.append(path)
            } else {
                batch.wholeFolders.append(path)
            }
        }
        return batch
    }

    public func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }
}
