/// One bubble of a level, copied out of the tree so the UI never reads the tree while the scan writes it
public struct LevelItem: Sendable, Equatable, Identifiable {
    /// Stable across scans: the file id. Made-up items use ids above 2^60
    public var id: UInt64
    public var name: String
    public var size: Int64
    public var logical: Int64
    public var items: UInt32
    public var mtime: UInt32
    public var flags: NodeFlags
    /// Index in the tree the item was copied from, `FileTree.none` for items that are not in the tree
    public var node: UInt32

    public init(
        id: UInt64, name: String, size: Int64, logical: Int64? = nil, items: UInt32 = 1, mtime: UInt32 = 0,
        flags: NodeFlags = [], node: UInt32 = FileTree.none
    ) {
        self.id = id
        self.name = name
        self.size = size
        self.logical = logical ?? size
        self.items = items
        self.mtime = mtime
        self.flags = flags
        self.node = node
    }

    public var isDirectory: Bool { flags.contains(.directory) }
    /// A folder the app can show the inside of
    public var canOpen: Bool {
        isDirectory && flags.isDisjoint(with: [.mountPoint, .dataless, .unreadable, .locked, .synthetic])
    }

    /// An app, a library: one bubble that opens only on purpose ("Show Package Contents")
    public var isPackage: Bool { flags.contains(.package) }
    /// A real file or folder with a path (not a total of small files, not a made-up bubble)
    public var isReal: Bool { flags.isDisjoint(with: [.aggregate, .synthetic]) && id < LevelItem.syntheticBase }

    public static let rootID: UInt64 = 1 << 61
    public static let aggregateBit: UInt64 = 1 << 62
    public static let syntheticBase: UInt64 = 1 << 60
}

public enum SortMode: String, Sendable, CaseIterable {
    case size, newest, oldest, name

    /// Indices of `items` in the order they are placed: the first one lands in the middle
    public func order(_ items: [LevelItem]) -> [Int] {
        items.indices.sorted { left, right in
            let a = items[left], b = items[right]
            switch self {
            case .size: if a.size != b.size { return a.size > b.size }
            case .newest: if a.mtime != b.mtime { return a.mtime > b.mtime }
            case .oldest: if a.mtime != b.mtime { return a.mtime < b.mtime }
            case .name:
                let order = a.name.lowercased().compare(b.name.lowercased())
                if order != 0 { return order < 0 }
            }
            return left < right
        }
    }
}

extension String {
    fileprivate func compare(_ other: String) -> Int { self < other ? -1 : self > other ? 1 : 0 }
}

extension FileTree {
    public func id(of node: UInt32) -> UInt64 {
        if node == 0 { return LevelItem.rootID }
        if flags(of: node).contains(.aggregate) { return id(of: parent[Int(node)]) | LevelItem.aggregateBit }
        return fileID[Int(node)]
    }

    public func item(_ node: UInt32) -> LevelItem {
        let index = Int(node)
        var itemFlags = flags(of: node)
        if isScanning(node) { itemFlags.insert(.scanning) }
        let name = name(of: node)
        if itemFlags.contains(.directory), node != 0, FileKind.isPackage(name: name) { itemFlags.insert(.package) }
        return LevelItem(
            id: id(of: node), name: name, size: size[index], logical: logical[index], items: items[index],
            mtime: mtime[index], flags: itemFlags, node: node)
    }

    /// Every child of `node`, the folded small files as one item with the `.aggregate` flag
    public func level(of node: UInt32) -> [LevelItem] {
        children(of: node).map { item($0) }
    }

    /// The `limit` biggest children (for the preview inside a folder bubble): ids and sizes, biggest first
    public func biggestChildren(of node: UInt32, limit: Int) -> [(id: UInt64, size: Int64, node: UInt32)] {
        var best: [(id: UInt64, size: Int64, node: UInt32)] = []
        for child in children(of: node) {
            let childSize = size[Int(child)]
            guard childSize > 0 else { continue }
            if best.count == limit, let last = best.last, last.size >= childSize { continue }
            let at = best.firstIndex { $0.size < childSize } ?? best.count
            best.insert((id(of: child), childSize, child), at: at)
            if best.count > limit { best.removeLast() }
        }
        return best
    }
}
