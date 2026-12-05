import BubbleCore
import Foundation

/// One level ready to draw: the bubbles, their places and what is inside the folders
struct Level {
    var containerID: UInt64 = LevelItem.rootID
    /// The folder on screen itself
    var folder = LevelItem(id: LevelItem.rootID, name: "", size: 0)
    /// Items of the bubbles, in the order of `circles`; the merged "smaller items" bubble is last when present
    var items: [LevelItem] = []
    var circles: [Circle] = []
    /// The bubbles stayed where they were on screen (a scan is filling the level in); false for a fresh packing
    var keptPlaces = false
    /// For each bubble: its biggest children with circles in the bubble's own unit circle
    var previews: [[(item: LevelItem, circle: Circle)]] = []
    /// How many real bubbles are shown (the merged one not counted)
    var shown = 0
    /// How many items the merged bubble stands for that could be opened as the next page
    var foldedCount = 0
    /// The merged bubble holds small files that are not listed yet
    var hasUnlisted = false
    /// How many components of the asked path still exist
    var matched = 0
}

enum LevelBuilder {
    /// Id of the "smaller items" bubble that stands for everything after the `skip` biggest items of a folder.
    /// Opening it makes the same id the container of the next page, so the canvas zooms into it
    static func mergedID(folder: UInt64, skip: Int) -> UInt64 {
        (folder | LevelItem.aggregateBit) ^ (UInt64(skip) << 36)
    }

    /// - anchors: where the bubbles of this folder are on screen right now (by item id). Given while a scan fills the
    ///   level in, so they stay where they are instead of being packed again
    /// - detail: the small files of this folder listed on demand; nil while only their total is known
    /// - extra: made-up top-level items (system volume, hidden space)
    /// - radius: points per layout unit (half the height of the canvas area), it decides what is too small to draw
    /// - aspect: width over height of the canvas area the bubbles spread over
    static func build(
        tree: FileTree, path: [String], skip: Int, sort: SortMode, limit: Int, radius: Double, aspect: Double,
        detail: [LevelItem]?, extra: [LevelItem], anchors: [UInt64: Circle] = [:], aggregateAnchor: Circle? = nil
    ) -> Level {
        var level = Level()
        let found = tree.resolve(path)
        level.matched = found.matched
        guard found.matched == path.count else { return level }
        let node = found.node
        level.folder = tree.item(node)

        var all = tree.level(of: node)
        var unlisted: LevelItem?
        if let index = all.firstIndex(where: { $0.flags.contains(.aggregate) }) {
            if detail == nil { unlisted = all[index] }
            all.remove(at: index)
        }
        if let detail { all.append(contentsOf: detail) }
        all.append(contentsOf: extra)
        // pages are cut by size whatever the sort is: "smaller items" always means smaller
        let bySize = SortMode.size.order(all)
        let page = bySize.dropFirst(skip).map { all[$0] }
        level.containerID = skip > 0 ? mergedID(folder: level.folder.id, skip: skip) : level.folder.id

        let minRadius = min(6 / max(radius, 1), 0.2)
        let layout = LevelLayout.make(
            sizes: page.map(\.size), order: sort.order(page), limit: limit, minRadius: minRadius,
            extraFoldedSize: unlisted?.size ?? 0, hasExtraFolded: unlisted != nil, aspect: aspect,
            anchors: anchors.isEmpty ? nil : page.map { anchors[$0.id] }, aggregateAnchor: aggregateAnchor)
        level.items = layout.bubbles.map { page[$0.index] }
        level.circles = layout.bubbles.map(\.circle)
        level.keptPlaces = layout.keptPlaces
        level.shown = layout.bubbles.count
        level.foldedCount = layout.folded.count
        level.hasUnlisted = unlisted != nil

        level.previews = zip(level.items, level.circles).map { item, circle in
            // a preview is drawn only where there is room for it
            // a package is one thing: no look inside until it is opened on purpose
            guard item.canOpen, !item.isPackage, item.node != FileTree.none, circle.r * radius >= 14 else { return [] }
            return preview(tree: tree, node: item.node, minRadius: 1.6 / (circle.r * radius))
        }
        if let merged = layout.aggregate {
            let count = layout.folded.reduce(Int(unlisted?.items ?? 0)) { $0 + (page[$1].isDirectory ? 1 : Int(max(page[$1].items, 1))) }
            level.items.append(LevelItem(
                id: mergedID(folder: level.folder.id, skip: skip + level.shown), name: "", size: layout.foldedSize,
                items: UInt32(clamping: count), flags: .aggregate))
            level.circles.append(merged)
            level.previews.append([])
        }
        return level
    }

    /// The 12 biggest children of a folder, packed the same way its own level would be; the rest takes room
    /// as one unseen circle, so the sizes inside stay honest
    private static func preview(tree: FileTree, node: UInt32, minRadius: Double) -> [(item: LevelItem, circle: Circle)] {
        let top = tree.biggestChildren(of: node, limit: 12)
        guard !top.isEmpty else { return [] }
        let rest = tree.size[Int(node)] - top.reduce(0) { $0 + $1.size }
        var radii = top.map { Double($0.size).squareRoot() }
        if rest > 0 { radii.append(Double(rest).squareRoot()) }
        let circles = CirclePacker.pack(radii)
        let outer = CirclePacker.enclose(circles)
        guard outer.r > 0 else { return [] }
        var result: [(item: LevelItem, circle: Circle)] = []
        for (index, child) in top.enumerated() {
            let circle = circles[index]
            let unit = Circle(x: (circle.x - outer.x) / outer.r, y: (circle.y - outer.y) / outer.r, r: circle.r / outer.r)
            if unit.r >= minRadius, !tree.flags(of: child.node).contains(.aggregate) {
                result.append((tree.item(child.node), unit))
            }
        }
        return result
    }
}
