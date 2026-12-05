import BubbleCore
import Darwin
import Foundation

/// Reads a folder tree on a pool of plain threads (the work is blocking system calls) and builds the tree behind
/// one lock. The UI never touches the tree: it asks for snapshots through `read`
public final class ScanEngine: @unchecked Sendable {
    public struct Options: Sendable {
        public var root: String
        public var rootName: String
        public var volumeUUID = ""
        public var threads = 8
        public var smallFileThreshold: Int64 = 1 << 20
        /// Real paths that are shown as locked and never opened (limited mode without Full Disk Access)
        public var skip: Set<String> = []
        /// `plain` only for benchmarks: without the APFS extras clones cannot be told apart
        public var detail = BulkDirectoryReader.Detail.standard

        public init(root: String, rootName: String) {
            self.root = root
            self.rootName = rootName
        }
    }

    public struct Progress: Sendable, Equatable {
        public var entries = 0
        public var directories = 0
        public var finished = false
        public var cancelled = false
    }

    public let options: Options
    private let builder: Locked<TreeBuilder>
    private let condition = NSCondition()
    private var pending: [(node: UInt32, path: String)] = []
    private var active = 0
    private var stopped = false
    private var running = 0
    private var onFinish: (@Sendable (Bool) -> Void)?

    public init(options: Options) {
        self.options = options
        var status = stat()
        let device: Int32? = lstat(options.root, &status) == 0 ? status.st_dev : nil
        let tree = FileTree(rootPath: options.root, rootName: options.rootName, volumeUUID: options.volumeUUID)
        builder = Locked(TreeBuilder(tree: tree, smallFileThreshold: options.smallFileThreshold, device: device))
    }

    /// A scan must never download anything from iCloud: dataless files stay dataless for this whole process
    public static func forbidDownloads() {
        // IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_OFF
        _ = setiopolicy_np(3, 0, 1)
    }

    /// Starts the threads. `finished` is called once, on a scanner thread, with false when the scan was cancelled
    public func start(finished: @escaping @Sendable (Bool) -> Void) {
        Self.forbidDownloads()
        condition.lock()
        onFinish = finished
        pending = [(0, options.root)]
        running = max(options.threads, 1)
        condition.unlock()
        for index in 0..<max(options.threads, 1) {
            let thread = Thread { [self] in work() }
            thread.name = "scan-\(index)"
            thread.qualityOfService = .userInitiated
            thread.stackSize = 1 << 20
            thread.start()
        }
    }

    public func cancel() {
        condition.lock()
        stopped = true
        condition.broadcast()
        condition.unlock()
    }

    /// Runs `body` with the tree as it is right now. Keep it short: the scanner waits meanwhile
    public func read<Result>(_ body: (FileTree) -> Result) -> Result {
        builder.withLock { body($0.tree) }
    }

    public var progress: Progress {
        let counts = builder.withLock { ($0.entriesSeen, $0.directoriesSeen, $0.tree.scannedAt) }
        condition.lock()
        defer { condition.unlock() }
        return Progress(entries: counts.0, directories: counts.1, finished: counts.2 != 0, cancelled: stopped)
    }

    /// A copy of the finished tree (for the cache)
    public func snapshot() -> FileTree { builder.withLock { $0.tree } }

    private func next() -> (node: UInt32, path: String)? {
        condition.lock()
        defer { condition.unlock() }
        while true {
            if stopped { return nil }
            if let task = pending.popLast() {
                active += 1
                return task
            }
            if active == 0 {
                condition.broadcast()
                return nil
            }
            condition.wait()
        }
    }

    private func work() {
        let reader = BulkDirectoryReader(detail: options.detail)
        var batch = DirectoryBatch()
        var found: [(node: UInt32, path: String)] = []
        while let task = next() {
            batch.removeAll()
            found.removeAll(keepingCapacity: true)
            let error = reader.read(path: task.path, into: &batch)
            let descents: [TreeBuilder.Descent] = builder.withLock { builder in
                if error != 0, batch.entries.isEmpty {
                    builder.fail(directory: task.node)
                    return []
                }
                return builder.commit(directory: task.node, batch: batch)
            }
            let prefix = task.path == "/" ? "/" : task.path + "/"
            for descent in descents {
                let start = Int(descent.nameStart)
                let name = String(decoding: batch.names[start..<start + Int(descent.nameLength)], as: UTF8.self)
                let path = prefix + name
                if !options.skip.isEmpty, options.skip.contains(path) {
                    builder.withLock { $0.mark(.locked, at: descent.node) }
                } else {
                    found.append((descent.node, path))
                }
            }
            condition.lock()
            pending.append(contentsOf: found)
            active -= 1
            if found.count > 1 { condition.broadcast() } else { condition.signal() }
            if pending.isEmpty, active == 0 { condition.broadcast() }
            condition.unlock()
        }
        condition.lock()
        running -= 1
        let last = running == 0
        let cancelled = stopped
        let callback = last ? onFinish : nil
        if last { onFinish = nil }
        condition.unlock()
        if last {
            if !cancelled { builder.withLock { $0.finish(at: Int64(Date().timeIntervalSince1970)) } }
            callback?(!cancelled)
        }
    }
}
