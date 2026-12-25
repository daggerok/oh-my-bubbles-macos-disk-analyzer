/// One entry of a directory as the file system reports it. Plain data, so the size rules can be tested without a disk
public struct RawEntry: Sendable {
    public enum Kind: UInt8, Sendable { case file, directory, symlink, other }

    public var nameStart: UInt32 = 0
    public var nameLength: UInt16 = 0
    public var kind: Kind = .file
    public var isMountPoint = false
    public var isDataless = false
    public var isRestricted = false
    public var isSparse = false
    public var mayShareBlocks = false
    public var device: Int32 = 0
    public var error: Int32 = 0
    public var fileID: UInt64 = 0
    /// Differs between the hard links of one inode
    public var linkID: UInt64 = 0
    public var linkCount: UInt32 = 1
    public var logical: Int64 = 0
    public var allocated: Int64 = 0
    /// Bytes freed at once if this file is removed; -1 when the file system did not say
    public var privateSize: Int64 = -1
    public var cloneID: UInt64 = 0
    /// Number of full clones of the data, 1 for a file nobody cloned
    public var cloneRefCount: UInt32 = 1
    public var mtime: UInt32 = 0

    public init() {}

    /// What the file system says about the entry itself. The protection policy depends on it, so every listing that
    /// becomes bubbles takes the flags from here
    public var stateFlags: NodeFlags {
        var flags: NodeFlags = []
        if kind == .symlink { flags.insert(.symlink) }
        if isSparse, kind != .directory { flags.insert(.sparse) }
        if isDataless { flags.insert(.dataless) }
        if isRestricted { flags.insert(.restricted) }
        return flags
    }
}

/// The listing of one directory: entries plus one shared buffer of UTF-8 names (no String per file)
public struct DirectoryBatch: Sendable {
    public var entries: [RawEntry] = []
    public var names: [UInt8] = []

    public init() {}

    public mutating func removeAll() {
        entries.removeAll(keepingCapacity: true)
        names.removeAll(keepingCapacity: true)
    }

    public mutating func append(_ entry: RawEntry, name: UnsafeRawBufferPointer) {
        var entry = entry
        entry.nameStart = UInt32(names.count)
        entry.nameLength = UInt16(min(name.count, Int(UInt16.max)))
        names.append(contentsOf: name.prefix(Int(entry.nameLength)))
        entries.append(entry)
    }

    public mutating func append(_ entry: RawEntry, name: String) {
        var name = name
        name.withUTF8 { append(entry, name: UnsafeRawBufferPointer($0)) }
    }

    public func name(of entry: RawEntry) -> String {
        String(decoding: names[Int(entry.nameStart)..<Int(entry.nameStart) + Int(entry.nameLength)], as: UTF8.self)
    }
}
