extension FileTree {
    /// The tree after one folder was read again, or after one node went away. Everything under `target` is replaced
    /// by what `sub` (a scan whose root is that folder) found; with `sub` nil the node itself is dropped.
    /// The totals of every ancestor follow. The result is a fresh compact tree: no leftovers of the old subtree
    public func replacing(_ target: UInt32, with sub: FileTree?) -> FileTree {
        guard Int(target) < count, target != 0 || sub != nil else { return self }
        var out = FileTree(rootPath: rootPath, rootName: name(of: 0), volumeUUID: volumeUUID)
        out.scannedAt = scannedAt
        out.reserve(count + (sub?.count ?? 0))
        out.copyValues(of: 0, from: self, to: 0)
        // (from the sub tree, node there, node in the new tree)
        var queue: [(Bool, UInt32, UInt32)] = [(false, 0, 0)]
        var newTarget = FileTree.none
        var newTargetParent = FileTree.none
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
            for child in range {
                if !fromSub, child == target, sub == nil {
                    newTargetParent = placed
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
        let old = Int(target)
        if let sub, newTarget != FileTree.none {
            let index = Int(newTarget)
            let delta = (sub.size[0] - size[old], sub.logical[0] - logical[old], Int64(sub.items[0]) - Int64(items[old]))
            out.add(to: newTarget, size: delta.0, logical: delta.1, items: delta.2)
            // the folder itself may have become readable or unreadable
            out.flags[index] &= ~NodeFlags.unreadable.rawValue
            out.flags[index] |= sub.flags[0] & NodeFlags.unreadable.rawValue
        } else if sub == nil, newTargetParent != FileTree.none {
            out.add(to: newTargetParent, size: -size[old], logical: -logical[old], items: -Int64(items[old]))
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
