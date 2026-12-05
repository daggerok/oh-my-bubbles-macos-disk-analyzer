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

    public var bubbles: [Bubble] = []
    /// Indices that did not get a bubble of their own, biggest first
    public var folded: [Int] = []
    public var foldedSize: Int64 = 0
    /// The "smaller items" bubble; nil when everything got its own
    public var aggregate: Circle?

    /// - order: indices in the order they should be placed (the first lands in the middle); nil means by size
    /// - extraFolded: something that is folded from the start (the small files of a folder that the tree holds
    ///   as one record)
    public static func make(
        sizes: [Int64], order: [Int]? = nil, limit: Int = 250, minRadius: Double = 0.012,
        extraFoldedSize: Int64 = 0, hasExtraFolded: Bool = false, aspect: Double? = nil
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
        return result
    }
}
