import Foundation

/// The tree as one flat byte block: a header and the raw arrays. This is the cache file before compression
extension FileTree {
    public static let formatVersion: UInt32 = 1
    private static let magic: UInt32 = 0x4F4D_4254  // "OMBT"

    public func encoded() -> Data {
        var data = Data()
        data.reserveCapacity(count * 54 + names.count + 256)
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func put(_ text: String) {
            let bytes = Array(text.utf8)
            put(UInt32(bytes.count))
            data.append(contentsOf: bytes)
        }
        func put<T>(_ array: [T]) { array.withUnsafeBytes { data.append(contentsOf: $0) } }
        put(Self.magic)
        put(Self.formatVersion)
        put(UInt64(count))
        put(UInt64(names.count))
        put(scannedAt)
        put(unreadableCount)
        put(rootPath)
        put(volumeUUID)
        put(parent); put(childStart); put(childCount); put(nameStart); put(nameLength)
        put(size); put(logical); put(fileID); put(flags); put(mtime); put(items); put(names)
        return data
    }

    /// nil for anything that is not a cache of this format version: the caller just scans again
    public init?(decoding data: Data) {
        var offset = 0
        func take<T: FixedWidthInteger>(_ type: T.Type) -> T? {
            let size = MemoryLayout<T>.size
            guard offset + size <= data.count else { return nil }
            defer { offset += size }
            return data.withUnsafeBytes { T(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: T.self)) }
        }
        func takeText() -> String? {
            guard let length = take(UInt32.self), offset + Int(length) <= data.count else { return nil }
            defer { offset += Int(length) }
            return String(decoding: data[data.startIndex + offset..<data.startIndex + offset + Int(length)], as: UTF8.self)
        }
        func takeArray<T>(_ type: T.Type, _ count: Int) -> [T]? {
            let bytes = count * MemoryLayout<T>.stride
            guard count >= 0, offset + bytes <= data.count else { return nil }
            defer { offset += bytes }
            return [T](unsafeUninitializedCapacity: count) { buffer, initialized in
                data.withUnsafeBytes { source in
                    UnsafeMutableRawBufferPointer(buffer).copyMemory(
                        from: UnsafeRawBufferPointer(rebasing: source[offset..<offset + bytes]))
                }
                initialized = count
            }
        }
        guard take(UInt32.self) == Self.magic, take(UInt32.self) == Self.formatVersion,
            let nodes = take(UInt64.self), let nameBytes = take(UInt64.self),
            nodes > 0, nodes < UInt64(UInt32.max), nameBytes < UInt64(UInt32.max),
            let scannedAt = take(Int64.self), let unreadable = take(UInt32.self),
            let rootPath = takeText(), let volumeUUID = takeText()
        else { return nil }
        let count = Int(nodes)
        guard let parent = takeArray(UInt32.self, count), let childStart = takeArray(UInt32.self, count),
            let childCount = takeArray(UInt32.self, count), let nameStart = takeArray(UInt32.self, count),
            let nameLength = takeArray(UInt16.self, count), let size = takeArray(Int64.self, count),
            let logical = takeArray(Int64.self, count), let fileID = takeArray(UInt64.self, count),
            let flags = takeArray(UInt16.self, count), let mtime = takeArray(UInt32.self, count),
            let items = takeArray(UInt32.self, count), let names = takeArray(UInt8.self, Int(nameBytes)),
            offset == data.count
        else { return nil }
        // a damaged file must not crash the app later: every index has to stay inside the arrays
        for node in 0..<count {
            let start = childStart[node]
            if start != Self.none, UInt64(start) + UInt64(childCount[node]) > nodes { return nil }
            if UInt64(nameStart[node]) + UInt64(nameLength[node]) > nameBytes { return nil }
            if node > 0, parent[node] >= nodes { return nil }
        }
        guard Self.isTree(parent: parent, childStart: childStart, childCount: childCount) else { return nil }
        self.rootPath = rootPath
        self.volumeUUID = volumeUUID
        self.scannedAt = scannedAt
        self.unreadableCount = unreadable
        self.parent = parent
        self.childStart = childStart
        self.childCount = childCount
        self.nameStart = nameStart
        self.nameLength = nameLength
        self.size = size
        self.logical = logical
        self.fileID = fileID
        self.flags = flags
        self.mtime = mtime
        self.items = items
        self.names = names
    }

    /// No loop, neither down the child lists nor up the parents: a walk over a damaged cache would never end
    private static func isTree(parent: [UInt32], childStart: [UInt32], childCount: [UInt32]) -> Bool {
        guard parent[0] == none else { return false }
        var listed = [Bool](repeating: false, count: parent.count)
        listed[0] = true
        var queue: [UInt32] = [0]
        var head = 0
        while head < queue.count {
            let node = queue[head]
            head += 1
            let start = childStart[Int(node)]
            guard start != none else { continue }
            for child in start..<start + childCount[Int(node)] {
                guard !listed[Int(child)], parent[Int(child)] == node else { return false }
                listed[Int(child)] = true
                queue.append(child)
            }
        }
        // records no list leads to (left behind by a graft) must still reach the root when walked up
        var walked = listed
        for node in parent.indices where !walked[node] {
            var trail: Set<Int> = []
            var current = node
            while !walked[current] {
                guard trail.insert(current).inserted, parent[current] != none else { return false }
                current = Int(parent[current])
            }
            for step in trail { walked[step] = true }
        }
        return true
    }
}
