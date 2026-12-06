/// The bubbles of one level: at most `limit` real bubbles, nothing smaller than `minRadius`, everything else
/// merged into one "smaller items" bubble.
/// Without `aspect` they sit inside a circle of radius 1 around (0, 0). With `aspect` (width over height) they
/// spread over a rectangle from (-aspect, -1) to (aspect, 1): biggest in the middle, the rest out to all four edges
public struct LevelLayout: Sendable, Equatable {
    public struct Bubble: Sendable, Equatable {
        /// Index into the sizes the layout was made from
        public let index: Int
        public let circle: Circle
    }

    /// Radius of the one bubble that stands for the whole root (the disk, later a folder or a file given on the
    /// command line): the biggest circle of the same space a level spreads over, so it comes as close to the edges
    /// as the bubbles of the level below (owner request R37). The space is the rectangle from (-aspect, -1) to
    /// (aspect, 1), and the view puts the same margin around it for both
    public static func rootRadius(aspect: Double) -> Double { min(max(aspect, 0), 1) }

    /// How far a set of circles reaches from the middle, as a share of the space of `aspect`: 1 touches an edge
    public static func reach(of circles: [Circle], aspect: Double) -> Double {
        circles.map { max((abs($0.x) + $0.r) / max(aspect, 0.05), abs($0.y) + $0.r) }.max() ?? 0
    }

    public var bubbles: [Bubble] = []
    /// Indices that did not get a bubble of their own, biggest first
    public var folded: [Int] = []
    public var foldedSize: Int64 = 0
    /// The "smaller items" bubble; nil when everything got its own
    public var aggregate: Circle?
    /// True when the bubbles kept the places they were given (`anchors`); false for a packing from scratch
    public var keptPlaces = false

    /// - order: indices in the order they should be placed (the first lands in the middle); nil means by size
    /// - extraFolded: something that is folded from the start (the small files of a folder that the tree holds
    ///   as one record)
    public static func make(
        sizes: [Int64], order: [Int]? = nil, limit: Int = 250, minRadius: Double = 0.012,
        extraFoldedSize: Int64 = 0, hasExtraFolded: Bool = false, aspect: Double? = nil,
        anchors: [Circle?]? = nil, aggregateAnchor: Circle? = nil
    ) -> LevelLayout {
        /// Packs and brings the result to unit size; returns the circles and the size of 1 unit before scaling
        func fitted(_ radii: [Double]) -> (circles: [Circle], unit: Double) {
            guard let aspect else {
                let circles = CirclePacker.pack(radii)
                let outer = CirclePacker.enclose(circles)
                let scale = outer.r > 0 ? 1 / outer.r : 1
                return (circles.map { Circle(x: ($0.x - outer.x) * scale, y: ($0.y - outer.y) * scale, r: $0.r * scale) }, outer.r)
            }
            // a cluster grown for exactly this shape often comes out rounder than the shape (a few big bubbles decide
            // it), so a few stronger pulls are tried too and the one that fills the rectangle best wins
            var best: (circles: [Circle], unit: Double) = ([], 0)
            for pull in [1, 1.4, 1.9] {
                let circles = CirclePacker.pack(radii, aspect: aspect >= 1 ? aspect * pull : aspect / pull)
                guard let first = circles.first else { return ([], 0) }
                var minX = first.x - first.r, maxX = first.x + first.r, minY = first.y - first.r, maxY = first.y + first.r
                for circle in circles {
                    minX = min(minX, circle.x - circle.r)
                    maxX = max(maxX, circle.x + circle.r)
                    minY = min(minY, circle.y - circle.r)
                    maxY = max(maxY, circle.y + circle.r)
                }
                // the bounding box of the cluster is fitted into the rectangle, centred
                let width = maxX - minX, height = maxY - minY
                guard width > 0, height > 0 else { return (circles, 0) }
                let scale = min(2 * aspect / width, 2 / height)
                guard best.circles.isEmpty || 1 / scale < best.unit else { continue }
                let midX = (minX + maxX) / 2, midY = (minY + maxY) / 2
                best = (circles.map { Circle(x: ($0.x - midX) * scale, y: ($0.y - midY) * scale, r: $0.r * scale) }, 1 / scale)
            }
            return best
        }
        let bySize = sizes.indices.sorted { sizes[$0] != sizes[$1] ? sizes[$0] > sizes[$1] : $0 < $1 }
        // when nothing has a size (a level of clones that own no bytes) every item still gets an equal bubble
        let allEmpty = bySize.first.map { sizes[$0] <= 0 } ?? true
        func weight(_ index: Int) -> Double { allEmpty ? 1 : Double(max(sizes[index], 0)) }
        var shown = bySize.prefix(limit).prefix { allEmpty || sizes[$0] > 0 }.count
        let rank = order ?? bySize
        var result = LevelLayout()

        for _ in 0..<6 {
            let visible = Set(bySize.prefix(shown))
            let placed = rank.filter { visible.contains($0) }
            let folded = Array(bySize.dropFirst(shown))
            let foldedSize = folded.reduce(extraFoldedSize) { $0 + max(sizes[$1], 0) }
            let hasAggregate = !folded.isEmpty || hasExtraFolded
            var radii = placed.map { weight($0).squareRoot() }
            if hasAggregate { radii.append((allEmpty ? 1 : Double(foldedSize)).squareRoot()) }
            var fit = fitted(radii)
            if hasAggregate, let last = radii.last, fit.unit > 0, last / fit.unit < minRadius {
                // the merged bubble must stay big enough to click
                radii[radii.count - 1] = minRadius * fit.unit * 1.05
                fit = fitted(radii)
            }
            let unit = fit.circles
            result = LevelLayout(
                bubbles: zip(placed, unit).map { Bubble(index: $0, circle: $1) },
                folded: folded, foldedSize: foldedSize, aggregate: hasAggregate ? unit.last : nil)
            // fold what came out too small to see and pack again
            let tooSmall = result.bubbles.filter { $0.circle.r < minRadius }.count
            if tooSmall == 0 || shown <= 1 { break }
            shown = max(shown - tooSmall, 1)
        }
        // a level that is already on screen (a scan is filling it in): every bubble stays where it was
        if let anchors, let aspect {
            var known = result.bubbles.map { anchors.indices.contains($0.index) ? anchors[$0.index] : nil }
            var fresh = result.bubbles.map(\.circle)
            if let merged = result.aggregate {
                // the merged bubble is the last circle of the packing
                fresh.append(merged)
                known.append(aggregateAnchor)
            }
            if let settled = settle(fresh: fresh, anchors: known, aspect: aspect) {
                result.bubbles = zip(result.bubbles, settled).map { Bubble(index: $0.index, circle: $1) }
                if result.aggregate != nil { result.aggregate = settled.last }
                result.keptPlaces = true
            }
        }
        return result
    }

    /// Keeps a picture still while its sizes change: every circle starts where it was (`anchors`; a new one where
    /// a fresh packing puts it), takes its new radius, overlaps are pushed apart a little at a time, nothing leaves
    /// the rectangle, and what still overlaps after that is solved by making all circles a little smaller.
    /// The cluster is never packed again and never re-centred. nil when too little of the picture is known
    /// (another folder) or nothing sensible comes out: then the fresh packing is used
    public static func settle(fresh: [Circle], anchors: [Circle?], aspect: Double) -> [Circle]? {
        let count = fresh.count
        guard count == anchors.count, count > 0, count <= 600 else { return nil }
        let known = anchors.compactMap { $0 }.count
        guard known * 2 >= count else { return nil }
        var x = [Double](repeating: 0, count: count), y = x
        let r = fresh.map(\.r)
        for index in 0..<count {
            x[index] = anchors[index]?.x ?? fresh[index].x
            y[index] = anchors[index]?.y ?? fresh[index].y
        }
        func clamp(_ index: Int) {
            let reachX = max(aspect - r[index], 0), reachY = max(1 - r[index], 0)
            x[index] = min(max(x[index], -reachX), reachX)
            y[index] = min(max(y[index], -reachY), reachY)
        }
        for index in 0..<count { clamp(index) }
        for _ in 0..<60 {
            var moved = false
            for first in 0..<count {
                for second in (first + 1)..<count where second < count {
                    var dx = x[second] - x[first], dy = y[second] - y[first]
                    let reach = r[first] + r[second]
                    var distance = (dx * dx + dy * dy).squareRoot()
                    guard distance < reach * 0.999 else { continue }
                    if distance < 1e-9 {
                        // two circles on one spot: any fixed direction will do
                        dx = 1e-3 * Double(1 + (first + second) % 3)
                        dy = 1e-3 * Double(1 + first % 2)
                        distance = (dx * dx + dy * dy).squareRoot()
                    }
                    // the smaller one gives way more
                    let push = (reach - distance) / distance * 0.5
                    let total = r[first] * r[first] + r[second] * r[second]
                    let shareFirst = total > 0 ? r[second] * r[second] / total : 0.5
                    x[first] -= dx * push * 2 * shareFirst
                    y[first] -= dy * push * 2 * shareFirst
                    x[second] += dx * push * 2 * (1 - shareFirst)
                    y[second] += dy * push * 2 * (1 - shareFirst)
                    moved = true
                }
            }
            for index in 0..<count { clamp(index) }
            if !moved { break }
        }
        // what is left of the overlaps: everything gets smaller by the same share, centres stay
        var shrink = 1.0
        for first in 0..<count {
            for second in (first + 1)..<count where second < count {
                let dx = x[second] - x[first], dy = y[second] - y[first]
                let reach = r[first] + r[second]
                let distance = (dx * dx + dy * dy).squareRoot()
                if distance < reach, reach > 0 { shrink = min(shrink, distance / reach) }
            }
        }
        guard shrink >= 0.55 else { return nil }
        return (0..<count).map { Circle(x: x[$0], y: y[$0], r: r[$0] * shrink) }
    }
}
