import BubbleCore
import Darwin

/// Lists a directory with getattrlistbulk: names and sizes of hundreds of entries per system call, no stat per file.
/// One reader per thread, it owns its buffer
public final class BulkDirectoryReader {
    /// How much is asked per entry. Measured in milestone 0 (docs/benchmarks.md): private size alone makes a scan
    /// about 3 times slower, the other APFS extras cost little, so `standard` leaves private size out
    public enum Detail: Sendable { case plain, standard, withPrivateSize }
    public let detail: Detail
    private let buffer: UnsafeMutableRawPointer
    private static let bufferSize = 256 * 1024

    // <sys/attr.h>, spelled out because the macros import with mixed signedness
    private static let cmnName: UInt32 = 0x0000_0001
    private static let cmnDevID: UInt32 = 0x0000_0002
    private static let cmnObjType: UInt32 = 0x0000_0008
    private static let cmnModTime: UInt32 = 0x0000_0400
    private static let cmnFlags: UInt32 = 0x0004_0000
    private static let cmnFileID: UInt32 = 0x0200_0000
    private static let cmnError: UInt32 = 0x2000_0000
    private static let cmnReturnedAttrs: UInt32 = 0x8000_0000
    private static let dirMountStatus: UInt32 = 0x0000_0004
    private static let fileLinkCount: UInt32 = 0x0000_0001
    private static let fileTotalSize: UInt32 = 0x0000_0002
    private static let fileAllocSize: UInt32 = 0x0000_0004
    private static let extPrivateSize: UInt32 = 0x0000_0008
    private static let extLinkID: UInt32 = 0x0000_0010
    private static let extCloneID: UInt32 = 0x0000_0100
    private static let extFlags: UInt32 = 0x0000_0200
    private static let extCloneRefCount: UInt32 = 0x0000_1000
    private static let optNoFollow: UInt64 = 0x0000_0001
    private static let optExtended: UInt64 = 0x0000_0020
    private static let mountPoint: UInt32 = 0x0000_0001
    private static let efIsSparse: UInt64 = 0x0000_0010
    private static let efMayShare: UInt64 = 0x0000_0001
    private static let sfDataless: UInt32 = 0x4000_0000
    private static let sfRestricted: UInt32 = 0x0008_0000
    private static let typeRegular: UInt32 = 1
    private static let typeDirectory: UInt32 = 2
    private static let typeSymlink: UInt32 = 5

    public init(detail: Detail = .standard) {
        self.detail = detail
        buffer = .allocate(byteCount: Self.bufferSize, alignment: 16)
    }

    deinit { buffer.deallocate() }

    /// Appends every entry of the directory at `path` to `batch`. Returns 0 or the errno that stopped it
    /// - stop: asked before every piece of a big folder; true ends the read with ECANCELED
    public func read(path: String, into batch: inout DirectoryBatch, stop: (() -> Bool)? = nil) -> Int32 {
        // O_NOFOLLOW: a symbolic link that replaced a folder is never followed
        let descriptor = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return errno }
        defer { close(descriptor) }

        var list = attrlist()
        list.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        list.commonattr = Self.cmnReturnedAttrs | Self.cmnError | Self.cmnName | Self.cmnDevID | Self.cmnObjType
            | Self.cmnModTime | Self.cmnFlags | Self.cmnFileID
        list.dirattr = Self.dirMountStatus
        list.fileattr = Self.fileLinkCount | Self.fileTotalSize | Self.fileAllocSize
        var options = Self.optNoFollow
        if detail != .plain {
            list.forkattr = Self.extLinkID | Self.extCloneID | Self.extFlags | Self.extCloneRefCount
            if detail == .withPrivateSize { list.forkattr |= Self.extPrivateSize }
            options |= Self.optExtended
        }

        var pieces = 0
        while true {
            // the first piece is free: most folders are one piece
            if pieces > 0, let stop, stop() { return ECANCELED }
            pieces += 1
            let count = getattrlistbulk(descriptor, &list, buffer, Self.bufferSize, options)
            if count < 0 {
                if errno == EINTR { continue }
                return errno
            }
            if count == 0 { return 0 }
            var entry = UnsafeRawPointer(buffer)
            for _ in 0..<count {
                let length = Int(entry.loadUnaligned(as: UInt32.self))
                parse(entry, of: descriptor, into: &batch)
                entry += length
            }
        }
    }

    private func parse(_ start: UnsafeRawPointer, of descriptor: Int32, into batch: inout DirectoryBatch) {
        var field = start + 4
        func take<T>(_ type: T.Type) -> T {
            defer { field += MemoryLayout<T>.size }
            return field.loadUnaligned(as: type)
        }
        let common = take(UInt32.self)
        _ = take(UInt32.self)
        let dir = take(UInt32.self)
        let file = take(UInt32.self)
        let fork = take(UInt32.self)

        var raw = RawEntry()
        if common & Self.cmnError != 0 { raw.error = Int32(bitPattern: take(UInt32.self)) }
        var name = UnsafeRawBufferPointer(start: nil, count: 0)
        if common & Self.cmnName != 0 {
            let reference = field
            let offset = Int(take(Int32.self))
            let length = Int(take(UInt32.self))
            // the length counts the terminating zero
            name = UnsafeRawBufferPointer(start: reference + offset, count: max(length - 1, 0))
        }
        if common & Self.cmnDevID != 0 { raw.device = take(Int32.self) }
        var type: UInt32 = 0
        if common & Self.cmnObjType != 0 { type = take(UInt32.self) }
        if common & Self.cmnModTime != 0 {
            let seconds = take(Int.self)
            _ = take(Int.self)
            raw.mtime = UInt32(clamping: seconds)
        }
        if common & Self.cmnFlags != 0 {
            let flags = take(UInt32.self)
            raw.isDataless = flags & Self.sfDataless != 0
            raw.isRestricted = flags & Self.sfRestricted != 0
        }
        if common & Self.cmnFileID != 0 { raw.fileID = take(UInt64.self) }
        if dir & Self.dirMountStatus != 0 { raw.isMountPoint = take(UInt32.self) & Self.mountPoint != 0 }
        if file & Self.fileLinkCount != 0 { raw.linkCount = take(UInt32.self) }
        if file & Self.fileTotalSize != 0 { raw.logical = take(Int64.self) }
        if file & Self.fileAllocSize != 0 { raw.allocated = take(Int64.self) }
        if fork & Self.extPrivateSize != 0 { raw.privateSize = take(Int64.self) }
        if fork & Self.extLinkID != 0 { raw.linkID = take(UInt64.self) }
        if fork & Self.extCloneID != 0 { raw.cloneID = take(UInt64.self) }
        if fork & Self.extFlags != 0 {
            let flags = take(UInt64.self)
            raw.isSparse = flags & Self.efIsSparse != 0
            raw.mayShareBlocks = flags & Self.efMayShare != 0
        }
        if fork & Self.extCloneRefCount != 0 { raw.cloneRefCount = take(UInt32.self) }

        switch type {
        case Self.typeDirectory: raw.kind = .directory
        case Self.typeRegular: raw.kind = .file
        case Self.typeSymlink: raw.kind = .symlink
        default: raw.kind = .other
        }
        // FAT32 leaves the allocated size out of its answer, only stat knows it there. Every other file system
        // answers, so no scan of them pays for this call
        if raw.kind != .directory, raw.logical > 0, file & Self.fileAllocSize == 0, let start = name.baseAddress {
            var status = stat()
            // the name ends with a zero in the buffer
            if fstatat(descriptor, start.assumingMemoryBound(to: CChar.self), &status, AT_SYMLINK_NOFOLLOW) == 0 {
                raw.allocated = Int64(status.st_blocks) * 512
            }
        }
        batch.append(raw, name: name)
    }
}
