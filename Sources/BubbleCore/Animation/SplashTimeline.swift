import Foundation

/// The moves of opening a folder (owner request R21): the clicked bubble spreads like water to the corners of the
/// window, breaks into drops where its children will be, and the drops grow into the children. Going back plays
/// the same moves from the end. Pure numbers: `u` runs 0...1 from "the parent level" to "the opened folder"
public enum SplashTimeline {
    /// Seconds of the whole transition when going back
    public static let duration = 0.7

    /// Going inside is a little quicker than going back (owner request R32): on the way in the new bubbles are the
    /// last thing to come, so the same seconds feel longer than on the way back, where the parent level is there
    /// almost at once. Same moves, same easing, less time
    public static func duration(entering: Bool) -> Double { entering ? 0.52 : duration }
    /// How much later the smallest child starts than the biggest
    public static let stagger: Float = 0.12
    /// A drop is this part of the bubble it becomes
    public static let dropSize: Float = 0.3

    /// Until this moment the water is one body drawn as metaballs (the clicked bubble and the drops, joined by a
    /// smooth union); after it every drop is a bubble of its own
    public static let handover: Float = 0.7
    /// How many children are drops of the water; the rest simply fade in
    public static let dropLimit = 64

    public struct Mass: Equatable, Sendable {
        /// 0 the bubble as it was, 1 covering the window
        public var grow: Float
        /// 0 the whole body, 1 drained away: the water runs off to the middle and leaves the drops behind
        public var drain: Float
        /// How far two bodies of water reach for each other, in level units (the smooth union); 0 none
        public var blend: Float
        /// How wavy the rim is, 0...1
        public var wobble: Float
        /// 0 the label and the look of the bubble, 1 a plain body of water
        public var plain: Float
    }

    public struct Drop: Equatable, Sendable {
        /// Radius as a part of the final radius (goes a little over 1 before it settles)
        public var size: Float
        public var alpha: Float
        /// 0 the color of the water it came from, 1 its own color
        public var tint: Float
        public var wobble: Float
        /// The name and the size come last
        public var label: Float
    }

    public struct Neighbour: Equatable, Sendable {
        /// 0 its own place, 1 pushed out by the growing bubble
        public var move: Float
        public var alpha: Float
    }

    /// The clicked bubble: grows until 0.45, then drains away until `handover` while the drops pinch off from it
    public static func mass(_ u: Float) -> Mass {
        Mass(
            grow: easeInOut(u / 0.45), drain: smooth(0.42, handover - 0.02, u), blend: 0.45 * (1 - smooth(0.56, handover, u)),
            wobble: smooth(0, 0.15, u), plain: smooth(0, 0.2, u))
    }

    /// The ring of a drop comes once it is a bubble of its own
    public static func ring(_ u: Float) -> Float { smooth(handover, 0.85, u) }

    /// A child of the opened folder. `delay` 0 for the biggest up to `stagger` for the smallest
    public static func drop(_ u: Float, delay: Float) -> Drop {
        let appear = smooth(0.35 + delay, 0.55 + delay, u)
        let start = 0.6 + delay * 0.5
        let growth = overshoot((u - start) / (1 - start))
        return Drop(
            size: dropSize * appear + (1 - dropSize) * growth, alpha: appear, tint: smooth(0.45, 0.75, u),
            wobble: appear * (1 - smooth(0.6, 0.9, u)), label: smooth(0.85, 1, u))
    }

    /// The other bubbles of the parent level: pushed out and gone before the water covers them
    public static func neighbour(_ u: Float) -> Neighbour {
        Neighbour(move: easeInOut(u / 0.45), alpha: 1 - smooth(0, 0.3, u))
    }

    /// What sits inside the children (the preview of the next level) comes with the labels
    public static func inside(_ u: Float) -> Float { smooth(0.8, 1, u) }

    /// Delays by size: the biggest goes first
    public static func delays(radii: [Float]) -> [Float] {
        guard radii.count > 1 else { return radii.map { _ in 0 } }
        let order = radii.indices.sorted { radii[$0] > radii[$1] }
        var result = [Float](repeating: 0, count: radii.count)
        for (rank, index) in order.enumerated() { result[index] = stagger * Float(rank) / Float(radii.count - 1) }
        return result
    }

    static func clamp(_ value: Float) -> Float { min(max(value, 0), 1) }

    static func smooth(_ from: Float, _ to: Float, _ value: Float) -> Float {
        let t = clamp((value - from) / (to - from))
        return t * t * (3 - 2 * t)
    }

    static func easeInOut(_ value: Float) -> Float {
        let t = clamp(value)
        return t < 0.5 ? 4 * t * t * t : 1 - powf(-2 * t + 2, 3) / 2
    }

    /// Ease out that goes about 8% past the end and comes back
    static func overshoot(_ value: Float) -> Float {
        let t = clamp(value)
        guard t > 0, t < 1 else { return t }
        let c: Float = 1.9
        return 1 + (c + 1) * powf(t - 1, 3) + c * powf(t - 1, 2)
    }
}
