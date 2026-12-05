public struct Circle: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var r: Double

    public init(x: Double = 0, y: Double = 0, r: Double) {
        self.x = x
        self.y = y
        self.r = r
    }
}

/// Front-chain circle packing (the method behind d3 packSiblings). Circles are placed in the given order: the
/// first sits at the origin, every next one touches two circles of the outer chain at the spot closest to the
/// origin, so the cluster grows as a spiral around the first circle.
/// The position of a circle depends only on the circles before it, never on the ones after
public enum CirclePacker {
    /// - aspect: width over height of the space to fill. 1 grows a round cluster; 1.6 lets it grow 1.6 times
    ///   further sideways than up and down, so the cluster becomes an oval that fills a wide rectangle
    public static func pack(_ radii: [Double], aspect: Double = 1) -> [Circle] {
        let stretch = 1 / max(aspect, 0.05)
        var circles = radii.map { Circle(r: max($0, 1e-9)) }
        let count = circles.count
        guard count > 1 else { return circles }
        circles[1].x = circles[0].r + circles[1].r
        guard count > 2 else { return circles }
        place(circles[1], circles[0], &circles[2])

        var next = [Int](repeating: 0, count: count)
        var previous = [Int](repeating: 0, count: count)
        var a = 0, b = 1
        next[0] = 1; previous[2] = 1
        next[1] = 2; previous[0] = 2
        next[2] = 0; previous[1] = 0

        func score(_ node: Int) -> Double {
            let first = circles[node], second = circles[next[node]]
            let sum = first.r + second.r
            let x = (first.x * second.r + second.x * first.r) / sum
            let y = (first.y * second.r + second.y * first.r) / sum
            // "closest to the origin" measured in the squeezed space: sideways counts less in a wide rectangle
            return x * x * stretch * stretch + y * y
        }

        var index = 3
        placing: while index < count {
            place(circles[a], circles[b], &circles[index])
            // the closest chain circle that the new one would overlap, walking the chain both ways
            var ahead = next[b], behind = previous[a]
            var aheadLength = circles[b].r, behindLength = circles[a].r
            repeat {
                if aheadLength <= behindLength {
                    if intersects(circles[ahead], circles[index]) {
                        b = ahead
                        next[a] = b
                        previous[b] = a
                        continue placing
                    }
                    aheadLength += circles[ahead].r
                    ahead = next[ahead]
                } else {
                    if intersects(circles[behind], circles[index]) {
                        a = behind
                        next[a] = b
                        previous[b] = a
                        continue placing
                    }
                    behindLength += circles[behind].r
                    behind = previous[behind]
                }
            } while ahead != next[behind]

            previous[index] = a
            next[index] = b
            next[a] = index
            previous[b] = index
            b = index
            // the pair of neighbours closest to the origin takes the next circle
            var best = a, bestScore = score(a)
            var node = next[b]
            while node != b {
                let candidate = score(node)
                if candidate < bestScore {
                    best = node
                    bestScore = candidate
                }
                node = next[node]
            }
            a = best
            b = next[a]
            index += 1
        }
        return circles
    }

    /// Puts `c` so that it touches both `b` and `a`
    private static func place(_ b: Circle, _ a: Circle, _ c: inout Circle) {
        let dx = b.x - a.x, dy = b.y - a.y
        let d2 = dx * dx + dy * dy
        guard d2 > 0 else {
            c.x = a.x + c.r
            c.y = a.y
            return
        }
        var a2 = a.r + c.r
        a2 *= a2
        var b2 = b.r + c.r
        b2 *= b2
        if a2 > b2 {
            let x = (d2 + b2 - a2) / (2 * d2)
            let y = max(0, b2 / d2 - x * x).squareRoot()
            c.x = b.x - x * dx - y * dy
            c.y = b.y - x * dy + y * dx
        } else {
            let x = (d2 + a2 - b2) / (2 * d2)
            let y = max(0, a2 / d2 - x * x).squareRoot()
            c.x = a.x + x * dx - y * dy
            c.y = a.y + x * dy + y * dx
        }
    }

    private static func intersects(_ a: Circle, _ b: Circle) -> Bool {
        let reach = a.r + b.r - 1e-6 * min(a.r, b.r)
        let dx = b.x - a.x, dy = b.y - a.y
        return reach > 0 && reach * reach > dx * dx + dy * dy
    }

    /// A circle that holds every given circle, within about 1% of the smallest possible one. It always encloses:
    /// the centre is approximated, the radius is then measured exactly
    public static func enclose(_ circles: [Circle]) -> Circle {
        guard let first = circles.first else { return Circle(r: 0) }
        var x = first.x, y = first.y
        func farthest() -> (index: Int, reach: Double) {
            var best = 0, reach = -1.0
            for (index, circle) in circles.enumerated() {
                let dx = circle.x - x, dy = circle.y - y
                let candidate = (dx * dx + dy * dy).squareRoot() + circle.r
                if candidate > reach {
                    reach = candidate
                    best = index
                }
            }
            return (best, reach)
        }
        guard circles.count > 1 else { return first }
        for step in 1...200 {
            let far = circles[farthest().index]
            let dx = far.x - x, dy = far.y - y
            let distance = (dx * dx + dy * dy).squareRoot()
            guard distance > 0 else { continue }
            // aim at the far side of the farthest circle, with a step that shrinks every round
            let pull = (distance + far.r) / distance / Double(step + 1)
            x += dx * pull
            y += dy * pull
        }
        return Circle(x: x, y: y, r: farthest().reach)
    }
}
