/// The bubbles of one level inside a circle of radius 1 around (0, 0): at most `limit` real bubbles, nothing
/// smaller than `minRadius`, everything else merged into one "smaller items" bubble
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
        extraFoldedSize: Int64 = 0, hasExtraFolded: Bool = false
    ) -> LevelLayout {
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
            var circles = CirclePacker.pack(radii)
            var outer = CirclePacker.enclose(circles)
            if hasAggregate, let last = radii.last, outer.r > 0, last / outer.r < minRadius {
                // the merged bubble must stay big enough to click
                radii[radii.count - 1] = minRadius * outer.r * 1.05
                circles = CirclePacker.pack(radii)
                outer = CirclePacker.enclose(circles)
            }
            let scale = outer.r > 0 ? 1 / outer.r : 1
            let unit = circles.map { Circle(x: ($0.x - outer.x) * scale, y: ($0.y - outer.y) * scale, r: $0.r * scale) }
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
