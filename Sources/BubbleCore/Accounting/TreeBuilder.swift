/// Turns directory listings into the tree and keeps the sizes honest:
/// - a hard-linked inode is counted once, at the link with the lowest link id
/// - the shared part of a clone group (files the file system reports as full clones of one data stream) is counted
///   once, at the member with the lowest file id; the others show only their private bytes, 0 when not measured
/// Owners are picked by lowest id, not by arrival, so any scan order gives the same picture
public struct TreeBuilder: Sendable {
    public private(set) var tree: FileTree
    /// A file is its own node from this many bytes on disk; smaller ones fold into one record per directory
    public let smallFileThreshold: Int64
    /// Entries on another device are other volumes: shown as mount points, never entered
    public var device: Int32?
    public private(set) var entriesSeen: Int = 0
    public private(set) var directoriesSeen: Int = 0

    private struct LinkOwner { var linkID: UInt64; var node: UInt32; var bytes: Int64 }
    private struct CloneGroup { var ownerFileID: UInt64; var ownerNode: UInt32; var ownerIsFile: Bool; var shared: Int64 }
    private var links: [UInt64: LinkOwner] = [:]
    private var clones: [UInt64: CloneGroup] = [:]

    public init(tree: FileTree, smallFileThreshold: Int64 = 1 << 20, device: Int32? = nil) {
        self.tree = tree
        self.smallFileThreshold = smallFileThreshold
        self.device = device
        // the root itself waits to be read
        self.tree.addPending(1, at: 0)
    }

    /// A directory to read next: its node and the range of its name in the batch it came from
    public struct Descent: Sendable {
        public let node: UInt32
        public let nameStart: UInt32
        public let nameLength: UInt16
    }

    /// The directory could not be opened or read
    public mutating func fail(directory: UInt32) {
        tree.insert(.unreadable, at: directory)
        tree.unreadableCount += 1
        directoriesSeen += 1
        tree.addPending(-1, at: directory)
    }

    /// A folder `commit` returned for reading that will not be read after all (limited mode)
    public mutating func skip(directory: UInt32, flag: NodeFlags) {
        tree.insert(flag, at: directory)
        tree.addPending(-1, at: directory)
    }

    /// True when at least one clone group or hard link was counted once: totals of single folders are then
    /// "about", because the shared bytes sit at one owner
    public private(set) var sawSharedSpace = false

    public mutating func finish(at seconds: Int64) {
        tree.scannedAt = seconds
        tree.pending = []
        links = [:]
        clones = [:]
    }

    /// Adds the listing of `directory` and returns the child directories that should be read
    public mutating func commit(directory: UInt32, batch: DirectoryBatch) -> [Descent] {
        directoriesSeen += 1
        entriesSeen += batch.entries.count
        var descents: [Descent] = []
        let start = UInt32(tree.count)
        var own = 0
        var hasSmall = false
        for entry in batch.entries {
            if entry.kind == .directory || entry.allocated >= smallFileThreshold { own += 1 } else { hasSmall = true }
        }
        // the aggregate record sits right after the own nodes, so its index is known before the files are counted
        let aggregate = hasSmall ? start + UInt32(own) : FileTree.none
        var smallSize: Int64 = 0, smallLogical: Int64 = 0, smallCount: Int64 = 0, smallNewest: UInt32 = 0
        aggregateAdjust = 0
        var totalLogical: Int64 = 0, totalItems: Int64 = 0

        for entry in batch.entries {
            let nameRange = Int(entry.nameStart)..<Int(entry.nameStart) + Int(entry.nameLength)
            if entry.kind == .directory {
                var flags: NodeFlags = .directory
                let otherVolume = entry.isMountPoint || (device != nil && entry.device != device)
                if otherVolume { flags.insert(.mountPoint) }
                if entry.isDataless { flags.insert(.dataless) }
                if entry.isRestricted { flags.insert(.restricted) }
                let node = tree.appendNode(parent: directory, name: batch.names[nameRange], flags: flags)
                tree.fileID[Int(node)] = entry.fileID
                tree.mtime[Int(node)] = entry.mtime
                if !otherVolume, !entry.isDataless {
                    tree.addPending(1, at: node)
                    descents.append(Descent(node: node, nameStart: entry.nameStart, nameLength: entry.nameLength))
                }
                continue
            }
            let isOwn = entry.allocated >= smallFileThreshold
            let node = isOwn ? UInt32(tree.count) : aggregate
            var flags: NodeFlags = []
            let shown = shownSize(of: entry, carrier: node, carrierIsFile: isOwn, batchStart: start, flags: &flags)
            totalLogical += entry.logical
            totalItems += 1
            if isOwn {
                if entry.kind == .symlink { flags.insert(.symlink) }
                if entry.isSparse { flags.insert(.sparse) }
                if entry.isDataless { flags.insert(.dataless) }
                if entry.isRestricted { flags.insert(.restricted) }
                let added = tree.appendNode(parent: directory, name: batch.names[nameRange], flags: flags)
                let index = Int(added)
                tree.size[index] = shown
                tree.logical[index] = entry.logical
                tree.fileID[index] = entry.fileID
                tree.mtime[index] = entry.mtime
                tree.items[index] = 1
            } else {
                smallSize += shown
                smallLogical += entry.logical
                smallCount += 1
                smallNewest = max(smallNewest, entry.mtime)
            }
        }
        if hasSmall {
            let node = tree.appendNode(parent: directory, name: [], flags: .aggregate)
            precondition(node == aggregate)
            let index = Int(node)
            tree.size[index] = smallSize + aggregateAdjust
            tree.logical[index] = smallLogical
            tree.items[index] = UInt32(clamping: smallCount)
            tree.mtime[index] = smallNewest
        }
        tree.childStart[Int(directory)] = start
        tree.childCount[Int(directory)] = UInt32(tree.count) - start
        // nodes of this batch were adjusted in place; sum them so in-batch moves are included
        var batchSize: Int64 = 0
        for child in start..<UInt32(tree.count) { batchSize += tree.size[Int(child)] }
        tree.add(to: directory, size: batchSize, logical: totalLogical, items: totalItems)
        tree.addPending(-1, at: directory)
        return descents
    }

    /// Bytes this entry adds to the picture, after hard-link and clone rules. `carrier` is the node that will hold them
    private mutating func shownSize(
        of entry: RawEntry, carrier: UInt32, carrierIsFile: Bool, batchStart: UInt32, flags: inout NodeFlags
    ) -> Int64 {
        guard entry.kind == .file else { return entry.allocated }
        if entry.linkCount > 1 {
            flags.insert(.hardLink)
            sawSharedSpace = true
            if let owner = links[entry.fileID] {
                guard entry.linkID < owner.linkID else { return 0 }
                move(-owner.bytes, at: owner.node, batchStart: batchStart)
                links[entry.fileID] = LinkOwner(linkID: entry.linkID, node: carrier, bytes: owner.bytes)
                return owner.bytes
            }
            links[entry.fileID] = LinkOwner(linkID: entry.linkID, node: carrier, bytes: entry.allocated)
            return entry.allocated
        }
        // a clone group exists only where the file system counts more than one full clone of the data
        guard entry.cloneRefCount > 1 else { return entry.allocated }
        flags.insert(.clone)
        sawSharedSpace = true
        // full clones share every block; the exact private size is known only when the scan asked for it
        let own = entry.privateSize >= 0 ? min(entry.privateSize, entry.allocated) : 0
        let shared = entry.allocated - own
        guard var group = clones[entry.cloneID] else {
            clones[entry.cloneID] = CloneGroup(
                ownerFileID: entry.fileID, ownerNode: carrier, ownerIsFile: carrierIsFile, shared: shared)
            return entry.allocated
        }
        let newShared = max(group.shared, shared)
        if entry.fileID < group.ownerFileID {
            move(-group.shared, at: group.ownerNode, batchStart: batchStart)
            group = CloneGroup(ownerFileID: entry.fileID, ownerNode: carrier, ownerIsFile: carrierIsFile, shared: newShared)
            clones[entry.cloneID] = group
            return own + newShared
        }
        if newShared != group.shared {
            move(newShared - group.shared, at: group.ownerNode, batchStart: batchStart)
            group.shared = newShared
            clones[entry.cloneID] = group
        }
        return own
    }

    /// Moves bytes on a node that already exists. A node of the batch being built is summed up later, so it is
    /// changed alone; an older node changes together with its ancestors
    private mutating func move(_ delta: Int64, at node: UInt32, batchStart: UInt32) {
        guard delta != 0 else { return }
        if node >= batchStart {
            if Int(node) < tree.count { tree.size[Int(node)] += delta } else { aggregateAdjust += delta }
        } else {
            tree.add(to: node, size: delta)
        }
    }

    /// Bytes moved away from the aggregate record of the batch being built, before that record exists
    private var aggregateAdjust: Int64 = 0
}
