import BubbleCore
import CryptoKit
import Foundation

/// Reads files for the duplicate search: what storage a file sits on, and its hashes
public enum FileHasher {
    private static let chunk = 1 << 20

    /// A file open for reading with plain `read` into one buffer that is used again for every piece. Nothing of
    /// Foundation is in the loop: `FileHandle.read(upToCount:)` hands out autoreleased data, and on a worker thread
    /// those pieces pile up until the whole file (and the next one) sits in memory - 86 GB once on the owner's Mac
    final class Reader {
        private let descriptor: Int32
        private let buffer: UnsafeMutableRawBufferPointer

        init?(path: String, capacity: Int) {
            descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
            guard descriptor >= 0 else { return nil }
            // straight from the disk: hundreds of GB of other people's files do not push everything else out of
            // the file cache of the system
            _ = fcntl(descriptor, F_NOCACHE, 1)
            buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: max(capacity, 1), alignment: 16384)
        }

        deinit {
            close(descriptor)
            buffer.deallocate()
        }

        /// The next piece of at most `count` bytes (never more than the buffer): empty at the end of the file, nil
        /// when reading failed. Valid until the next call
        func piece(_ count: Int) -> UnsafeRawBufferPointer? {
            let wanted = min(count, buffer.count)
            var filled = 0
            while filled < wanted {
                let got = read(descriptor, buffer.baseAddress! + filled, wanted - filled)
                if got < 0 {
                    if errno == EINTR { continue }
                    return nil
                }
                if got == 0 { break }
                filled += got
            }
            return UnsafeRawBufferPointer(rebasing: buffer[0 ..< filled])
        }

        func seek(to offset: Int64) -> Bool { lseek(descriptor, off_t(offset), SEEK_SET) >= 0 }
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
        let part = DuplicateFinder.partialBytes
        guard let reader = Reader(path: path, capacity: part) else { return nil }
        var hash = SHA256()
        guard let head = reader.piece(part) else { return nil }
        hash.update(bufferPointer: head)
        if size > Int64(part) {
            guard reader.seek(to: max(size - Int64(part), Int64(part))), let tail = reader.piece(part) else { return nil }
            hash.update(bufferPointer: tail)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// SHA-256 of the whole file, read in pieces of 1 MB into one buffer; nil when it cannot be read or the search
    /// was stopped. Memory: one buffer, whatever the size of the file
    public static func full(path: String, cancelled: () -> Bool = { false }) -> String? {
        guard let reader = Reader(path: path, capacity: chunk) else { return nil }
        var hash = SHA256()
        while true {
            if cancelled() { return nil }
            guard let next = reader.piece(chunk) else { return nil }
            if next.isEmpty { break }
            hash.update(bufferPointer: next)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func sameBytes(_ first: String, _ second: String) -> Bool {
        guard let a = Reader(path: first, capacity: chunk), let b = Reader(path: second, capacity: chunk) else { return false }
        while true {
            guard let left = a.piece(chunk), let right = b.piece(chunk), left.count == right.count else { return false }
            if left.isEmpty { return true }
            if memcmp(left.baseAddress!, right.baseAddress!, left.count) != 0 { return false }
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
        root: String, candidates: [[DuplicateFile]], cache: HashCache, cancelled: Locked<Bool>, workers: Int = 2,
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
            // a few readers, not one per core: the search is a background job and the disk is one
            let next = Locked(0)
            DispatchQueue.concurrentPerform(iterations: min(workers, files.count)) { _ in
                while true {
                    let index = next.withLock { value -> Int in
                        value += 1
                        return value - 1
                    }
                    guard index < files.count else { return }
                    if !stopped() { body(files[index], PathDisplay.join(root, files[index].path)) }
                    let now = counter.withLock { state -> Progress in
                        state.done += 1
                        return state
                    }
                    if now.done % 16 == 0 || now.done == now.total { progress(now) }
                }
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
