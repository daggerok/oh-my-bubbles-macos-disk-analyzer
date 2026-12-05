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

    private static func score(_ circle: Circle) -> Double { (circle.x * circle.x + circle.y * circle.y).squareRoot() - circle.r }
}
