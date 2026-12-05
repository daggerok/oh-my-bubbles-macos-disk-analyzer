import BubbleCore
import CryptoKit
import Foundation

/// Reads files for the duplicate search: what storage a file sits on, and its hashes
public enum FileHasher {
    private static let chunk = 1 << 20

    /// The next piece of a file: empty at its end, nil when reading failed
    private static func piece(_ handle: FileHandle, _ count: Int) -> Data? {
        do { return try handle.read(upToCount: count) ?? Data() } catch { return nil }
    }

    /// The same number for hard links of one file and for APFS clones of one data stream; nil when the file is
    /// gone, is not a regular file, or no longer has `size` bytes (it changed since the scan)
    public static func storage(path: String, size: Int64) -> UInt64? {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, Int64(info.st_size) == size else { return nil }
        // clone id and how many files share it (the same attributes the scanner reads in bulk)
        var list = attrlist()
        list.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
        list.forkattr = 0x0000_0100 | 0x0000_1000
        var buffer = [UInt8](repeating: 0, count: 64)
        let options = UInt32(FSOPT_ATTR_CMN_EXTENDED) | UInt32(FSOPT_NOFOLLOW)
        guard getattrlist(path, &list, &buffer, buffer.count, options) == 0 else { return UInt64(info.st_ino) }
        return buffer.withUnsafeBytes { raw -> UInt64 in
            // length, the set of returned attributes (5 groups), then the values in the order of their bits
            let returnedFork = raw.loadUnaligned(fromByteOffset: 4 + 16, as: UInt32.self)
            var offset = 4 + 20
            var cloneID: UInt64 = 0
            var references: UInt32 = 1
            if returnedFork & 0x0000_0100 != 0 {
                cloneID = raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
                offset += 8
            }
            if returnedFork & 0x0000_1000 != 0 { references = raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
            // clones of one stream share the clone id; everything else is told apart by its inode
            return references > 1 && cloneID != 0 ? cloneID | (1 << 63) : UInt64(info.st_ino)
        }
    }

    /// SHA-256 of the first and the last 64 KB
    public static func partial(path: String, size: Int64) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        var hash = SHA256()
        let part = DuplicateFinder.partialBytes
        guard let head = piece(handle, part) else { return nil }
        hash.update(data: head)
        if size > Int64(part) {
            guard (try? handle.seek(toOffset: UInt64(max(size - Int64(part), Int64(part))))) != nil, let tail = piece(handle, part) else { return nil }
            hash.update(data: tail)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// SHA-256 of the whole file, read in pieces; nil when it cannot be read or the search was stopped
    public static func full(path: String, cancelled: () -> Bool = { false }) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        var hash = SHA256()
        while true {
            if cancelled() { return nil }
            guard let next = piece(handle, chunk) else { return nil }
            if next.isEmpty { break }
            hash.update(data: next)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func sameBytes(_ first: String, _ second: String) -> Bool {
        guard let a = FileHandle(forReadingAtPath: first), let b = FileHandle(forReadingAtPath: second) else { return false }
        defer {
            try? a.close()
            try? b.close()
        }
        while true {
            guard let left = piece(a, chunk), let right = piece(b, chunk), left == right else { return false }
            if left.isEmpty { return true }
        }
    }
}

/// The search itself: candidates of the same size -> the same first and last 64 KB -> the same SHA-256.
/// Reads only; can be stopped at any file; hashes go into the cache so the next pass is short
public enum DuplicateScanner {
    public struct Progress: Sendable, Equatable {
        public var done = 0
        public var total = 0
        public init() {}
    }

    public static func run(
        root: String, candidates: [[DuplicateFile]], cache: HashCache, cancelled: Locked<Bool>,
        progress: @escaping @Sendable (Progress) -> Void
    ) -> (groups: [DuplicateGroup], cache: HashCache)? {
        let stopped: @Sendable () -> Bool = { cancelled.withLock { $0 } }
        let box = Locked(cache)
        let counter = Locked(Progress())
        func each(_ files: [DuplicateFile], _ body: @escaping @Sendable (DuplicateFile, String) -> Void) {
            counter.withLock {
                $0 = Progress()
                $0.total = files.count
            }
            DispatchQueue.concurrentPerform(iterations: files.count) { index in
                if !stopped() { body(files[index], PathDisplay.join(root, files[index].path)) }
                let now = counter.withLock { state -> Progress in
                    state.done += 1
                    return state
                }
                if now.done % 16 == 0 || now.done == now.total { progress(now) }
            }
        }

        // 1. storage and the cheap hash of every candidate the cache does not know
        let all = candidates.flatMap { $0 }
        each(all.filter { cache.entry(for: $0) == nil }) { file, path in
            guard let storage = FileHasher.storage(path: path, size: file.logical), let partial = FileHasher.partial(path: path, size: file.logical)
            else { return }
            box.withLock { $0.set(HashCache.Entry(partial: partial, full: nil, storage: storage), for: file) }
        }
        if stopped() { return nil }
        var known = box.withLock { $0 }
        let narrowed = candidates.flatMap { DuplicateFinder.refine($0) { known.entry(for: $0)?.partial } }

        // 2. the whole file, only for those that still look the same. Hard links and clones of one another need no
        // reading: one of each storage is hashed, the rest take its answer
        var readers: [DuplicateFile] = []
        for group in narrowed {
            var seen = Set<UInt64>()
            for file in group {
                guard let entry = known.entry(for: file), entry.full == nil, seen.insert(entry.storage).inserted else { continue }
                readers.append(file)
            }
        }
        each(readers) { file, path in
            guard let full = FileHasher.full(path: path, cancelled: stopped) else { return }
            box.withLock { cache in
                guard var entry = cache.entry(for: file) else { return }
                entry.full = full
                cache.set(entry, for: file)
            }
        }
        if stopped() { return nil }
        known = box.withLock { $0 }
        var groups: [DuplicateGroup] = []
        for group in narrowed {
            // files on one storage are the same bytes by definition
            var byStorage: [UInt64: String] = [:]
            for file in group { if let entry = known.entry(for: file), let full = entry.full { byStorage[entry.storage] = full } }
            for same in DuplicateFinder.refine(group, by: { file in known.entry(for: file).flatMap { $0.full ?? byStorage[$0.storage] } }) {
                groups.append(DuplicateGroup(files: same.map { file in
                    var file = file
                    file.storage = known.entry(for: file)?.storage ?? 0
                    return file
                }))
            }
        }
        known.keep(only: all)
        return (DuplicateFinder.sorted(groups), known)
    }
}

/// "Merge into clones": a copy is replaced by an APFS clone of the file that stays. The content is compared byte
/// by byte first, the clone is made next to the copy and takes its place in one atomic rename, so the name never
/// points at anything but the full content. Frees the space of the copy and removes nothing
public enum CloneMerger {
    public enum Failure: Error, Equatable { case differs, cannotClone(Int32), cannotSwap(Int32) }

    public static func replace(copy: String, withCloneOf keeper: String) throws {
        guard FileHasher.sameBytes(copy, keeper) else { throw Failure.differs }
        let temporary = copy + ".ohmybubbles-clone-" + UUID().uuidString
        guard clonefile(keeper, temporary, 0) == 0 else { throw Failure.cannotClone(errno) }
        // the copy keeps its own dates, permissions and extended attributes
        _ = copyfile(copy, temporary, nil, copyfile_flags_t(COPYFILE_METADATA))
        guard rename(temporary, copy) == 0 else {
            let code = errno
            unlink(temporary)
            throw Failure.cannotSwap(code)
        }
    }
}

extension ScanCache {
    private func hashFile(volumeUUID: String) -> URL {
        folder.appending(path: "hashes-\(volumeUUID.isEmpty ? "folder" : volumeUUID).json")
    }

    public func saveHashes(_ cache: HashCache, volumeUUID: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: hashFile(volumeUUID: volumeUUID), options: .atomic)
    }

    public func loadHashes(volumeUUID: String) -> HashCache {
        (try? Data(contentsOf: hashFile(volumeUUID: volumeUUID))).flatMap { try? JSONDecoder().decode(HashCache.self, from: $0) } ?? HashCache()
    }
}
