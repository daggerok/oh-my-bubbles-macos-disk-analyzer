extension FileTree {
    /// The tree after one folder was read again, or after one node went away. Everything under `target` is replaced
    /// by what `sub` (a scan whose root is that folder) found; with `sub` nil the node itself is dropped.
    /// The totals of every ancestor follow. The result is a fresh compact tree: no leftovers of the old subtree
    public func replacing(_ target: UInt32, with sub: FileTree?) -> FileTree {
        guard Int(target) < count, target != 0 || sub != nil else { return self }
        guard let sub else { return rebuilt(target: FileTree.none, sub: nil, dropped: [target]) }
        return rebuilt(target: target, sub: sub, dropped: [])
    }

    /// The same for a folder whose own list was read again but not what lies deeper: the folders named in `keeping`
    /// were left out by that scan (they are empty stubs in `sub`) and keep the content the tree already has.
    /// A stub whose file id is not the one the tree knows is another folder under the old name: it comes back in
    /// `stale` and has to be read in full
    public func replacing(_ target: UInt32, with sub: FileTree, keeping: Set<String>) -> (tree: FileTree, stale: [String]) {
        guard Int(target) < count else { return (self, []) }
        var stale: [String] = []
        let tree = rebuilt(target: target, sub: sub, dropped: [], keeping: keeping, stale: &stale)
        return (tree, stale)
    }

    /// The fast way to put a folder read again into a big tree: its new content is added at the end and the folder
    /// points there; the old records stay behind unreachable until `compacted()`. Costs what the folder holds, not
    /// what the tree holds. `keeping` and the result as in `replacing(_:with:keeping:)`
    public mutating func graft(_ target: UInt32, with sub: FileTree, keeping: Set<String> = []) -> [String] {
        guard Int(target) < count else { return [] }
        var known: [String: UInt32] = [:]
        if !keeping.isEmpty {
            for child in children(of: target) where flags(of: child).contains(.directory) { known[name(of: child)] = child }
        }
        var stale: [String] = []
        var kept: (size: Int64, logical: Int64, items: Int64) = (0, 0, 0)
        let old = (size: size[Int(target)], logical: logical[Int(target)], items: Int64(items[Int(target)]))
        childStart[Int(target)] = FileTree.none
        childCount[Int(target)] = 0
        var queue: [(UInt32, UInt32)] = [(0, target)]
        var head = 0
        while head < queue.count {
            let (node, placed) = queue[head]
            head += 1
            let range = sub.children(of: node)
            guard !range.isEmpty else { continue }
            let start = UInt32(count)
            for child in range {
                if node == 0, sub.flags(of: child).contains(.directory) {
                    let name = sub.name(of: child)
                    if keeping.contains(name), let before = known[name] {
                        if fileID[Int(before)] == sub.fileID[Int(child)] {
                            let from = Int(nameStart[Int(before)])
                            let bytes = Array(names[from..<from + Int(nameLength[Int(before)])])
                            let added = appendNode(parent: placed, name: bytes[...], flags: flags(of: before))
                            copyValues(of: before, from: self, to: added)
                            childStart[Int(added)] = childStart[Int(before)]
                            childCount[Int(added)] = childCount[Int(before)]
                            for moved in children(of: added) { parent[Int(moved)] = added }
                            kept.size += size[Int(before)]
                            kept.logical += logical[Int(before)]
                            kept.items += Int64(items[Int(before)])
                            continue
                        }
                        stale.append(name)
                    }
                }
                let from = Int(sub.nameStart[Int(child)])
                let added = appendNode(
                    parent: placed, name: sub.names[from..<from + Int(sub.nameLength[Int(child)])], flags: sub.flags(of: child))
                copyValues(of: child, from: sub, to: added)
                if sub.childStart[Int(child)] != FileTree.none { queue.append((child, added)) }
            }
            childStart[Int(placed)] = start
            childCount[Int(placed)] = UInt32(count) - start
        }
        add(
            to: target, size: sub.size[0] + kept.size - old.size, logical: sub.logical[0] + kept.logical - old.logical,
            items: Int64(sub.items[0]) + kept.items - old.items)
        flags[Int(target)] &= ~NodeFlags.unreadable.rawValue
        flags[Int(target)] |= sub.flags[0] & NodeFlags.unreadable.rawValue
        return stale
    }

    /// The same tree without the records `graft` left behind, with a fresh count of unreadable folders
    public func compacted() -> FileTree {
        rebuilt(target: FileTree.none, sub: nil, dropped: [])
    }

    /// The tree without `nodes` (removed items), totals of their ancestors lowered. The root is never dropped
    public func removing(_ nodes: Set<UInt32>) -> FileTree {
        let valid = nodes.filter { $0 != 0 && Int($0) < count }
        return valid.isEmpty ? self : rebuilt(target: FileTree.none, sub: nil, dropped: valid)
    }

    private func rebuilt(target: UInt32, sub: FileTree?, dropped: Set<UInt32>) -> FileTree {
        var stale: [String] = []
        return rebuilt(target: target, sub: sub, dropped: dropped, keeping: [], stale: &stale)
    }

    private func rebuilt(target: UInt32, sub: FileTree?, dropped: Set<UInt32>, keeping: Set<String>, stale: inout [String]) -> FileTree {
        // what the kept folders hold: the scan of the folder did not count them
        var kept: (size: Int64, logical: Int64, items: Int64) = (0, 0, 0)
        var out = FileTree(rootPath: rootPath, rootName: name(of: 0), volumeUUID: volumeUUID)
        out.scannedAt = scannedAt
        out.reserve(count + (sub?.count ?? 0))
        out.copyValues(of: 0, from: self, to: 0)
        // (from the sub tree, node there, node in the new tree)
        var queue: [(Bool, UInt32, UInt32)] = [(false, 0, 0)]
        var newTarget = FileTree.none
        // (dropped node, its parent in the new tree)
        var gone: [(UInt32, UInt32)] = []
        if target == 0 { newTarget = 0 }
        var head = 0
        while head < queue.count {
            let (inSub, node, placed) = queue[head]
            head += 1
            var source = inSub ? sub! : self
            var from = node
            if !inSub, node == target, let sub {
                source = sub
                from = 0
            }
            let fromSub = inSub || (node == target && sub != nil)
            let range = source.children(of: from)
            guard !range.isEmpty else { continue }
            let start = UInt32(out.count)
            let atTarget = !inSub && node == target && sub != nil && !keeping.isEmpty
            for child in range {
                if atTarget, source.flags(of: child).contains(.directory) {
                    let name = source.name(of: child)
                    if keeping.contains(name), let old = self.child(of: target, named: name), flags(of: old).contains(.directory) {
                        if fileID[Int(old)] == source.fileID[Int(child)] {
                            let from = Int(nameStart[Int(old)])
                            let added = out.appendNode(
                                parent: placed, name: names[from..<from + Int(nameLength[Int(old)])], flags: flags(of: old))
                            out.copyValues(of: old, from: self, to: added)
                            kept.size += size[Int(old)]
                            kept.logical += logical[Int(old)]
                            kept.items += Int64(items[Int(old)])
                            if childStart[Int(old)] != FileTree.none { queue.append((false, old, added)) }
                            continue
                        }
                        stale.append(name)
                    }
                }
                if !fromSub, dropped.contains(child) {
                    gone.append((child, placed))
                    continue
                }
                let start = Int(source.nameStart[Int(child)])
                let added = out.appendNode(
                    parent: placed, name: source.names[start..<start + Int(source.nameLength[Int(child)])],
                    flags: source.flags(of: child))
                out.copyValues(of: child, from: source, to: added)
                if !fromSub, child == target { newTarget = added }
                if source.childStart[Int(child)] != FileTree.none || (!fromSub && child == target) {
                    queue.append((fromSub, child, added))
                }
            }
            if UInt32(out.count) > start {
                out.childStart[Int(placed)] = start
                out.childCount[Int(placed)] = UInt32(out.count) - start
            }
        }
        if let sub, newTarget != FileTree.none {
            let index = Int(newTarget)
            let old = Int(target)
            let delta = (
                sub.size[0] + kept.size - size[old], sub.logical[0] + kept.logical - logical[old],
                Int64(sub.items[0]) + kept.items - Int64(items[old]))
            out.add(to: newTarget, size: delta.0, logical: delta.1, items: delta.2)
            // the folder itself may have become readable or unreadable
            out.flags[index] &= ~NodeFlags.unreadable.rawValue
            out.flags[index] |= sub.flags[0] & NodeFlags.unreadable.rawValue
        }
        for (node, parent) in gone {
            let old = Int(node)
            let files = flags(of: node).contains(.directory) ? Int64(items[old]) : Int64(max(items[old], 1))
            out.add(to: parent, size: -size[old], logical: -logical[old], items: -files)
        }
        var unreadable: UInt32 = 0
        for flags in out.flags where flags & NodeFlags.unreadable.rawValue != 0 { unreadable += 1 }
        out.unreadableCount = unreadable
        return out
    }

    private mutating func reserve(_ capacity: Int) {
        parent.reserveCapacity(capacity)
        childStart.reserveCapacity(capacity)
        childCount.reserveCapacity(capacity)
        nameStart.reserveCapacity(capacity)
        nameLength.reserveCapacity(capacity)
        size.reserveCapacity(capacity)
        logical.reserveCapacity(capacity)
        fileID.reserveCapacity(capacity)
        flags.reserveCapacity(capacity)
        mtime.reserveCapacity(capacity)
        items.reserveCapacity(capacity)
    }

    private mutating func copyValues(of node: UInt32, from source: FileTree, to placed: UInt32) {
        let from = Int(node), to = Int(placed)
        size[to] = source.size[from]
        logical[to] = source.logical[from]
        fileID[to] = source.fileID[from]
        mtime[to] = source.mtime[from]
        items[to] = source.items[from]
    }
}
