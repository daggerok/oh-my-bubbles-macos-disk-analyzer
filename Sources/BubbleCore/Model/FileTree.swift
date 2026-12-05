/// The scanned disk as flat arrays: one index per node, no object per file.
/// The children of a directory are one contiguous range, added when its listing arrives
public struct FileTree: Sendable, Equatable {
    public static let none = UInt32.max

    public internal(set) var parent: [UInt32] = []
    public internal(set) var childStart: [UInt32] = []
    public internal(set) var childCount: [UInt32] = []
    public internal(set) var nameStart: [UInt32] = []
    public internal(set) var nameLength: [UInt16] = []
    /// Bytes on disk this node stands for; for a directory the sum of everything read below it so far
    public internal(set) var size: [Int64] = []
    public internal(set) var logical: [Int64] = []
    public internal(set) var fileID: [UInt64] = []
    public internal(set) var flags: [UInt16] = []
    public internal(set) var mtime: [UInt32] = []
    /// Files below a directory; files folded into an aggregate node; 1 for a file
    public internal(set) var items: [UInt32] = []
    public internal(set) var names: [UInt8] = []
    /// While a scan runs: how many folders at or below each node still wait to be read. Empty before and after
    /// (a finished or cached tree has nothing pending), and not part of the cache
    public internal(set) var pending: [UInt32] = []

    /// Real path of node 0, for example /System/Volumes/Data
    public var rootPath: String
    public var volumeUUID: String
    /// Seconds since 1970 when the scan finished, 0 while it runs
    public var scannedAt: Int64 = 0
    public var unreadableCount: UInt32 = 0

    public init(rootPath: String, rootName: String, volumeUUID: String = "") {
        self.rootPath = rootPath
        self.volumeUUID = volumeUUID
        _ = appendNode(parent: Self.none, name: Array(rootName.utf8)[...], flags: .directory)
    }

    public var count: Int { parent.count }

    public func flags(of node: UInt32) -> NodeFlags { NodeFlags(rawValue: flags[Int(node)]) }

    /// True while a scan still has folders to read at or below `node`
    public func isScanning(_ node: UInt32) -> Bool { Int(node) < pending.count && pending[Int(node)] > 0 }

    /// One more (or one fewer) folder to read at `node`, counted on every ancestor too
    mutating func addPending(_ delta: Int32, at node: UInt32) {
        var current = node
        while current != Self.none {
            let index = Int(current)
            if index >= pending.count { pending.append(contentsOf: repeatElement(0, count: index + 1 - pending.count)) }
            pending[index] = UInt32(clamping: Int64(pending[index]) + Int64(delta))
            current = parent[index]
        }
    }

    public func name(of node: UInt32) -> String {
        let start = Int(nameStart[Int(node)])
        return String(decoding: names[start..<start + Int(nameLength[Int(node)])], as: UTF8.self)
    }

    public func children(of node: UInt32) -> Range<UInt32> {
        let start = childStart[Int(node)]
        guard start != Self.none else { return 0..<0 }
        return start..<start + childCount[Int(node)]
    }

    public func child(of node: UInt32, named name: String) -> UInt32? {
        let wanted = Array(name.utf8)
        for child in children(of: node) where nameLength[Int(child)] == wanted.count {
            let start = Int(nameStart[Int(child)])
            if names[start..<start + wanted.count].elementsEqual(wanted) { return child }
        }
        return nil
    }

    /// The node at `components` below the root, or the deepest ancestor that still exists, with how many components matched
    public func resolve(_ components: [String]) -> (node: UInt32, matched: Int) {
        var node: UInt32 = 0
        for (index, component) in components.enumerated() {
            guard let next = child(of: node, named: component) else { return (node, index) }
            node = next
        }
        return (node, components.count)
    }

    /// Names from the root (not included) down to `node`
    public func components(of node: UInt32) -> [String] {
        var result: [String] = []
        var current = node
        while current != 0, current != Self.none {
            result.append(name(of: current))
            current = parent[Int(current)]
        }
        return result.reversed()
    }

    @discardableResult
    mutating func appendNode(parent: UInt32, name: ArraySlice<UInt8>, flags: NodeFlags) -> UInt32 {
        let index = UInt32(self.parent.count)
        self.parent.append(parent)
        childStart.append(Self.none)
        childCount.append(0)
        nameStart.append(UInt32(names.count))
        nameLength.append(UInt16(name.count))
        names.append(contentsOf: name)
        size.append(0)
        logical.append(0)
        fileID.append(0)
        self.flags.append(flags.rawValue)
        mtime.append(0)
        items.append(0)
        return index
    }

    /// Adds to `node` and every ancestor, so each folder total stays right for what has been read so far
    mutating func add(to node: UInt32, size deltaSize: Int64, logical deltaLogical: Int64 = 0, items deltaItems: Int64 = 0) {
        var current = node
        while current != Self.none {
            let index = Int(current)
            size[index] += deltaSize
            logical[index] += deltaLogical
            items[index] = UInt32(clamping: Int64(items[index]) + deltaItems)
            current = parent[index]
        }
    }

    mutating func insert(_ flag: NodeFlags, at node: UInt32) {
        flags[Int(node)] |= flag.rawValue
    }
}
