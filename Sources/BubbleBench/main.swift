import BubbleCore
import BubbleScan
import Foundation

// Milestone 0 numbers, see docs/benchmarks.md
// swift run -c release BubbleBench scan <folder> [threads] [plain|private]   one scan, entries per second
// swift run -c release BubbleBench shares <folder>                   how many files share blocks, and how
let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    print("usage: BubbleBench scan <folder> [threads] [plain|private] | shares <folder>")
    exit(2)
}
let root = URL(filePath: arguments[2]).standardizedFileURL.path(percentEncoded: false)
let rootPath = root.count > 1 && root.hasSuffix("/") ? String(root.dropLast()) : root

switch arguments[1] {
case "scan":
    var options = ScanEngine.Options(root: rootPath, rootName: rootPath)
    options.threads = arguments.count > 3 ? Int(arguments[3]) ?? 8 : 8
    if arguments.count > 4 { options.detail = arguments[4] == "plain" ? .plain : arguments[4] == "private" ? .withPrivateSize : .standard }
    if arguments.contains("limited") {
        // what the app does without Full Disk Access: protected home folders are not opened, so macOS asks nothing
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false).trimmingCharacters(in: ["/"])
        options.skip = LimitedMode.skippedFolders(home: PathDisplay.dataVolume + "/" + home)
            .union(LimitedMode.skippedFolders(home: "/" + home))
    }
    let engine = ScanEngine(options: options)
    let done = DispatchSemaphore(value: 0)
    let started = Date()
    engine.start { _ in done.signal() }
    done.wait()
    let seconds = Date().timeIntervalSince(started)
    let progress = engine.progress
    let summary = engine.read { tree in
        (tree.count, tree.size[0], tree.logical[0], tree.unreadableCount, tree.names.count)
    }
    var usage = rusage_info_current()
    _ = withUnsafeMutablePointer(to: &usage) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_CURRENT, $0) }
    }
    print("threads \(options.threads) detail \(options.detail)")
    print("entries \(progress.entries) directories \(progress.directories) nodes \(summary.0) name bytes \(summary.4)")
    print(String(format: "seconds %.2f entries per second %.0f", seconds, Double(progress.entries) / seconds))
    print("on disk \(ByteFormat.string(summary.1)) logical \(ByteFormat.string(summary.2)) unreadable \(summary.3)")
    print("peak memory \(ByteFormat.string(Int64(usage.ri_lifetime_max_phys_footprint)))")
    if arguments.contains("cache") {
        // the cache round trip, into the repo's own .build folder
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: ".build/bench-cache", directoryHint: .isDirectory)
        let cache = ScanCache(folder: folder)
        let tree = engine.snapshot()
        var mark = Date()
        try cache.save(tree)
        let saved = Date().timeIntervalSince(mark)
        let bytes = (try? FileManager.default.attributesOfItem(atPath: cache.file(volumeUUID: "").path(percentEncoded: false))[.size] as? Int64) ?? 0
        mark = Date()
        let loaded = cache.load(volumeUUID: "", rootPath: rootPath)
        print(String(format: "cache save %.2f s load %.2f s", saved, Date().timeIntervalSince(mark)), "file \(ByteFormat.string(bytes)) equal \(loaded == tree)")
        // what a quit of 1.3.1 did on the main thread after quiet rounds: tidy the tree, then write it
        mark = Date()
        let tidy = tree.compacted()
        print(String(format: "compacting %.2f s", Date().timeIntervalSince(mark)), "nodes \(tidy.count)")
        cache.clear()
    }
case "shares":
    // single thread walk that only counts, to see what the APFS extras look like on a real disk
    let reader = BulkDirectoryReader(detail: .withPrivateSize)
    var stack = [rootPath]
    var batch = DirectoryBatch()
    var files = 0, hasPrivate = 0, privateLess = 0, refAbove1 = 0, mayShare = 0, cloneNotFile = 0, hardLinks = 0
    var allocated: Int64 = 0, privateTotal: Int64 = 0, clonedAllocated: Int64 = 0
    var status = stat()
    lstat(rootPath, &status)
    while let path = stack.popLast() {
        batch.removeAll()
        _ = reader.read(path: path, into: &batch)
        for entry in batch.entries {
            if entry.kind == .directory {
                if !entry.isMountPoint, !entry.isDataless, entry.device == status.st_dev {
                    stack.append((path == "/" ? "" : path) + "/" + batch.name(of: entry))
                }
                continue
            }
            guard entry.kind == .file else { continue }
            files += 1
            allocated += entry.allocated
            if entry.privateSize >= 0 { hasPrivate += 1; privateTotal += entry.privateSize }
            if entry.privateSize >= 0, entry.privateSize < entry.allocated { privateLess += 1 }
            if entry.cloneRefCount > 1 { refAbove1 += 1; clonedAllocated += entry.allocated }
            if entry.mayShareBlocks { mayShare += 1 }
            if entry.cloneID != entry.fileID { cloneNotFile += 1 }
            if entry.linkCount > 1 { hardLinks += 1 }
        }
    }
    print("files \(files) with private size \(hasPrivate) private below allocated \(privateLess)")
    print("clone ref count above 1: \(refAbove1) may share blocks: \(mayShare) clone id differs from file id: \(cloneNotFile)")
    print("hard links \(hardLinks)")
    print("allocated \(ByteFormat.string(allocated)) private \(ByteFormat.string(privateTotal)) allocated in clones \(ByteFormat.string(clonedAllocated))")
default:
    print("unknown command \(arguments[1])")
    exit(2)
}
