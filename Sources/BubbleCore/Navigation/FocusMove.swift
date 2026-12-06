/// Keyboard focus over the bubbles: an arrow key moves to the nearest bubble in that direction
public enum FocusMove {
    public enum Direction: Sendable { case left, right, up, down }

    /// Index of the bubble to focus next, nil when there is none that way. `circles` use the canvas axes:
    /// x grows to the right, y grows downwards. With no focus yet the bubble nearest to the middle is taken
    public static func next(from current: Int?, in circles: [Circle], _ direction: Direction) -> Int? {
        guard !circles.isEmpty else { return nil }
        guard let current, circles.indices.contains(current) else {
            return circles.indices.min { score(circles[$0]) < score(circles[$1]) }
        }
        let origin = circles[current]
        var best: (index: Int, cost: Double)?
        for (index, circle) in circles.enumerated() where index != current {
            let dx = circle.x - origin.x, dy = circle.y - origin.y
            let (along, across): (Double, Double)
            switch direction {
            case .right: (along, across) = (dx, dy)
            case .left: (along, across) = (-dx, dy)
            case .down: (along, across) = (dy, dx)
            case .up: (along, across) = (-dy, dx)
            }
            // only what lies that way, inside a 45 degree cone first; sideways distance counts double
            guard along > 0, abs(across) <= along * 1.5 else { continue }
            let cost = along + 2 * abs(across)
            if best == nil || cost < best!.cost { best = (index, cost) }
        }
        return best?.index
    }

    /// Up and Down: the previous and the next item of the level, in the order of the current sort (the order the
    /// level lists its items in; the "smaller items" bubble is last). With no focus Down lands on the first item
    /// and Up on the last. The ends hold: Up at the first and Down at the last item stay there, so holding a key
    /// never jumps from the smallest back to the biggest. Tab walks the same order and goes around (`wraps`).
    /// nil when the level is empty
    public static func step(from current: Int?, count: Int, by: Int, wraps: Bool = false) -> Int? {
        guard count > 0, by != 0 else { return count > 0 ? current : nil }
        guard let current, current >= 0, current < count else { return by > 0 ? 0 : count - 1 }
        let next = current + by
        if wraps { return ((next % count) + count) % count }
        return min(max(next, 0), count - 1)
    }

    /// Coming back to a level from a folder inside it: the item of that folder, so Up and Down go on from there.
    /// `left` is the path of the place that was left, `here` the path of the level on screen, `names` its items
    /// in order. nil when the place left is not a child of this level, or its bubble is folded into "smaller items"
    public static func returning(from left: [String], to here: [String], names: [String]) -> Int? {
        guard left.count == here.count + 1, Array(left.prefix(here.count)) == here, let name = left.last else { return nil }
        return names.firstIndex(of: name)
    }

    private static func score(_ circle: Circle) -> Double { (circle.x * circle.x + circle.y * circle.y).squareRoot() - circle.r }
}
