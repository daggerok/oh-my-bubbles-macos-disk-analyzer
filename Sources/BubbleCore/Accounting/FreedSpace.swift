/// How much space a removal really frees. Fed with every file that is going away:
/// - a plain file frees what it holds on disk
/// - a hard-linked file frees its bytes only when all its names go
/// - a clone frees the shared bytes only when every clone of the data goes
/// Clones are told apart by what the file system reports (full clones of one data stream), so the result is "about"
public struct FreedSpace: Sendable, Equatable {
    private struct Group: Sendable, Equatable { var seen: UInt32; var total: UInt32; var bytes: Int64 }

    public private(set) var files = 0
    /// Files and folders that are only in iCloud: they free nothing here and go from iCloud too
    public private(set) var inCloud = 0
    /// Bytes on disk of everything fed in, shared or not
    public private(set) var onDisk: Int64 = 0
    private var plain: Int64 = 0
    private var links: [UInt64: Group] = [:]
    private var clones: [UInt64: Group] = [:]

    public init() {}

    public mutating func add(_ entry: RawEntry) {
        if entry.isDataless { inCloud += 1 }
        guard entry.kind != .directory else { return }
        files += 1
        if entry.kind == .file, entry.linkCount > 1 {
            var group = links[entry.fileID] ?? Group(seen: 0, total: entry.linkCount, bytes: entry.allocated)
            if group.seen == 0 { onDisk += entry.allocated }
            group.seen += 1
            links[entry.fileID] = group
        } else if entry.kind == .file, entry.cloneRefCount > 1 {
            var group = clones[entry.cloneID] ?? Group(seen: 0, total: entry.cloneRefCount, bytes: 0)
            if group.seen == 0 { onDisk += entry.allocated }
            group.seen += 1
            group.bytes = max(group.bytes, entry.allocated)
            clones[entry.cloneID] = group
        } else {
            plain += entry.allocated
            onDisk += entry.allocated
        }
    }

    /// Bytes that come back once the items are gone (and the Trash is empty)
    public var freed: Int64 {
        plain + (Array(links.values) + Array(clones.values)).reduce(0) { $0 + ($1.seen >= $1.total ? $1.bytes : 0) }
    }

    /// Bytes that stay on disk because other copies or names of the same data are kept
    public var kept: Int64 { onDisk - freed }
}
