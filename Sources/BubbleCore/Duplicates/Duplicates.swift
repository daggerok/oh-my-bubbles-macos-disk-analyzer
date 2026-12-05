/// One file that may have twins: where it is and what the scan knows about it
public struct DuplicateFile: Sendable, Equatable, Codable {
    /// Below the scan root
    public var path: [String]
    public var fileID: UInt64
    /// Bytes of content
    public var logical: Int64
    public var mtime: UInt32
    /// What tells files apart that already share their storage: the same number for hard links of one file and
    /// for APFS clones of one data stream; 0 until the file was looked at
    public var storage: UInt64 = 0

    public init(path: [String], fileID: UInt64, logical: Int64, mtime: UInt32, storage: UInt64 = 0) {
        self.path = path
        self.fileID = fileID
        self.logical = logical
        self.mtime = mtime
        self.storage = storage
    }

    public var name: String { path.last ?? "" }
}

/// Which copy of a group stays when "the others" are selected for removal
public enum KeepRule: String, Sendable, CaseIterable {
    case newest, oldest, shortestPath

    public var title: String {
        switch self {
        case .newest: tr("Keep the newest")
        case .oldest: tr("Keep the oldest")
        case .shortestPath: tr("Keep the one with the shortest path")
        }
    }
}

/// Files with the same content, byte for byte
public struct DuplicateGroup: Sendable, Equatable, Identifiable {
    public var files: [DuplicateFile]
    public var id: String { files.first.map { $0.path.joined(separator: "/") } ?? "" }
    public var size: Int64 { files.first?.logical ?? 0 }

    public init(files: [DuplicateFile]) { self.files = files }

    /// How many separate pieces of storage hold this content. Hard links and clones of each other count once
    public var storages: Int { Set(files.map { $0.storage == 0 ? $0.fileID : $0.storage }).count }

    /// True when every copy already shares its space with the others: removing any frees nothing
    public var alreadyShared: Bool { storages <= 1 }

    /// Bytes that come back when one copy stays
    public var reclaimable: Int64 { Int64(max(storages - 1, 0)) * size }

    public func keeper(_ rule: KeepRule) -> DuplicateFile? {
        switch rule {
        case .newest: files.max { ($0.mtime, $1.path.count, $1.path.joined()) < ($1.mtime, $0.path.count, $0.path.joined()) }
        case .oldest: files.min { ($0.mtime, $0.path.count, $0.path.joined()) < ($1.mtime, $1.path.count, $1.path.joined()) }
        case .shortestPath:
            files.min {
                let (a, b) = ($0.path.joined(separator: "/"), $1.path.joined(separator: "/"))
                return (a.count, a) < (b.count, b)
            }
        }
    }

    /// Everything but the keeper; `picked` (a path) wins over the rule
    public func others(_ rule: KeepRule, picked: [String]? = nil) -> [DuplicateFile] {
        let kept = picked.flatMap { path in files.first { $0.path == path } } ?? keeper(rule)
        return files.filter { $0.path != kept?.path }
    }
}

/// The pure half of the search: who could be a twin of whom, and how groups narrow down as hashes arrive
public enum DuplicateFinder {
    public static let minSize: Int64 = 1 << 20
    /// The first and the last 64 KB are hashed before the whole file is
    public static let partialBytes = 64 << 10

    /// Regular files of at least `minSize` bytes of content, grouped by that size; only groups of two or more
    public static func candidates(in tree: FileTree, minSize: Int64 = minSize, cancelled: () -> Bool = { false }) -> [[DuplicateFile]] {
        var bySize: [Int64: [UInt32]] = [:]
        for node in 1..<max(tree.count, 1) {
            if node & 0xFFFF == 0, cancelled() { return [] }
            let flags = tree.flags(of: UInt32(node))
            guard flags.isDisjoint(with: [.directory, .aggregate, .synthetic, .dataless, .unreadable, .mountPoint]) else { continue }
            let logical = tree.logical[node]
            guard logical >= minSize else { continue }
            bySize[logical, default: []].append(UInt32(node))
        }
        return bySize.values.filter { $0.count > 1 }.map { nodes in
            nodes.map { DuplicateFile(path: tree.components(of: $0), fileID: tree.fileID[Int($0)], logical: tree.logical[Int($0)], mtime: tree.mtime[Int($0)]) }
        }
        .sorted { ($0[0].logical, $0[0].path.joined()) > ($1[0].logical, $1[0].path.joined()) }
    }

    /// Splits a group by a key (a hash); files without a key (unreadable, changed) drop out, groups of one too
    public static func refine<Key: Hashable>(_ group: [DuplicateFile], by key: (DuplicateFile) -> Key?) -> [[DuplicateFile]] {
        var buckets: [Key: [DuplicateFile]] = [:]
        var order: [Key] = []
        for file in group {
            guard let value = key(file) else { continue }
            if buckets[value] == nil { order.append(value) }
            buckets[value, default: []].append(file)
        }
        return order.compactMap { buckets[$0].flatMap { $0.count > 1 ? $0 : nil } }
    }

    /// Biggest win first; groups that free nothing last
    public static func sorted(_ groups: [DuplicateGroup]) -> [DuplicateGroup] {
        groups.sorted { ($0.reclaimable, $0.size, $1.id) > ($1.reclaimable, $1.size, $0.id) }
    }

    /// "Duplicates: 14 GB in 230 groups": only groups that free something count
    public static func summary(_ groups: [DuplicateGroup]) -> (bytes: Int64, groups: Int) {
        let real = groups.filter { !$0.alreadyShared }
        return (real.reduce(0) { $0 + $1.reclaimable }, real.count)
    }

    /// Bytes of duplicate copies inside a folder (every copy there that has a twin with its own storage somewhere)
    public static func bytes(inside folder: [String], of groups: [DuplicateGroup]) -> Int64 {
        var total: Int64 = 0
        for group in groups where !group.alreadyShared {
            for file in group.files where file.path.count > folder.count && file.path.starts(with: folder) { total += group.size }
        }
        return total
    }
}

/// Hashes the search already paid for, so the next pass reads only new and changed files
public struct HashCache: Sendable, Codable, Equatable {
    public struct Entry: Sendable, Codable, Equatable {
        public var partial: String
        public var full: String?
        public var storage: UInt64

        public init(partial: String, full: String?, storage: UInt64) {
            self.partial = partial
            self.full = full
            self.storage = storage
        }
    }

    public private(set) var entries: [String: Entry] = [:]

    public init() {}

    /// A file is the same file while its id, size and time are the same
    public static func key(_ file: DuplicateFile) -> String { "\(file.fileID):\(file.logical):\(file.mtime)" }

    public func entry(for file: DuplicateFile) -> Entry? { entries[Self.key(file)] }

    public mutating func set(_ entry: Entry, for file: DuplicateFile) { entries[Self.key(file)] = entry }

    /// Drops what no candidate asks for any more (removed and changed files)
    public mutating func keep(only files: [DuplicateFile]) {
        let wanted = Set(files.map(Self.key))
        entries = entries.filter { wanted.contains($0.key) }
    }
}
