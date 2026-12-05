import Foundation
import Testing
@testable import BubbleCore

@Suite("A level stays still while a scan fills it in")
struct StableLayoutTests {
    /// Sizes like a real folder: a few big ones and a long tail
    private func sizes(_ count: Int, seed: UInt64) -> [Int64] {
        var state = seed
        func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 33) / Double(1 << 31)
        }
        return (0..<count).map { _ in Int64(1_000_000 + pow(next(), 4) * 80_000_000_000) }
    }

    private func inside(_ layout: LevelLayout, aspect: Double, _ note: String) {
        var circles = layout.bubbles.map(\.circle)
        if let merged = layout.aggregate { circles.append(merged) }
        for circle in circles {
            #expect(abs(circle.x) + circle.r <= aspect + 1e-6, "\(note): x \(circle.x) r \(circle.r)")
            #expect(abs(circle.y) + circle.r <= 1 + 1e-6, "\(note): y \(circle.y) r \(circle.r)")
        }
    }

    private func apart(_ layout: LevelLayout, _ note: String) {
        var circles = layout.bubbles.map(\.circle)
        if let merged = layout.aggregate { circles.append(merged) }
        for (index, first) in circles.enumerated() {
            for second in circles[(index + 1)...] {
                let distance = ((first.x - second.x) * (first.x - second.x) + (first.y - second.y) * (first.y - second.y)).squareRoot()
                #expect(distance >= (first.r + second.r) * 0.995, "\(note)")
            }
        }
    }

    @Test("every circle is inside the rectangle, whatever the sizes and the shape of the window", arguments: [0.6, 1.0, 1.3, 1.78, 2.6])
    func fits(aspect: Double) {
        for seed in 1...8 {
            let sizes = sizes(5 + seed * 17, seed: UInt64(seed) * 77)
            let layout = LevelLayout.make(sizes: sizes, limit: 250, minRadius: 0.012, extraFoldedSize: 5_000_000, hasExtraFolded: seed % 2 == 0, aspect: aspect)
            inside(layout, aspect: aspect, "fresh \(aspect) \(seed)")
        }
    }

    @Test("sizes that grow a little move no centre by more than a little", arguments: [1.0, 1.3, 1.78])
    func still(aspect: Double) {
        var sizes = sizes(60, seed: 42)
        var layout = LevelLayout.make(sizes: sizes, aspect: aspect)
        // twenty updates of a running scan: every size grows by up to 3 percent
        for step in 0..<20 {
            var before: [Int: Circle] = [:]
            for bubble in layout.bubbles { before[bubble.index] = bubble.circle }
            for index in sizes.indices { sizes[index] += sizes[index] * Int64((index + step) % 4) / 100 }
            let next = LevelLayout.make(sizes: sizes, aspect: aspect, anchors: sizes.indices.map { before[$0] }, aggregateAnchor: layout.aggregate)
            for bubble in next.bubbles {
                guard let old = before[bubble.index] else { continue }
                let moved = ((bubble.circle.x - old.x) * (bubble.circle.x - old.x) + (bubble.circle.y - old.y) * (bubble.circle.y - old.y)).squareRoot()
                #expect(moved < 0.06, "step \(step): bubble \(bubble.index) moved \(moved)")
            }
            inside(next, aspect: aspect, "settled \(step)")
            apart(next, "settled \(step)")
            layout = next
        }
    }

    @Test("a fresh packing of the same sizes would have moved them: the anchors are what keeps the picture still")
    func freshMoves() {
        var sizes = sizes(60, seed: 42)
        let first = LevelLayout.make(sizes: sizes, aspect: 1.3)
        // one item overtakes its neighbours, as it does when a scan reaches a big folder
        sizes[7] *= 6
        let fresh = LevelLayout.make(sizes: sizes, aspect: 1.3)
        var before: [Int: Circle] = [:]
        for bubble in first.bubbles { before[bubble.index] = bubble.circle }
        func worst(_ layout: LevelLayout) -> Double {
            layout.bubbles.compactMap { bubble in before[bubble.index].map { (($0.x - bubble.circle.x) * ($0.x - bubble.circle.x) + ($0.y - bubble.circle.y) * ($0.y - bubble.circle.y)).squareRoot() } }.max() ?? 0
        }
        let settled = LevelLayout.make(sizes: sizes, aspect: 1.3, anchors: sizes.indices.map { before[$0] }, aggregateAnchor: first.aggregate)
        #expect(worst(settled) < worst(fresh))
        inside(settled, aspect: 1.3, "overtake")
        apart(settled, "overtake")
    }

    @Test("new bubbles appear, another folder is packed fresh")
    func newcomers() {
        let sizes = sizes(30, seed: 5)
        let first = LevelLayout.make(sizes: Array(sizes.prefix(20)), aspect: 1.3)
        var anchors = [Circle?](repeating: nil, count: 30)
        for bubble in first.bubbles { anchors[bubble.index] = bubble.circle }
        let grown = LevelLayout.make(sizes: sizes, aspect: 1.3, anchors: anchors)
        inside(grown, aspect: 1.3, "newcomers")
        apart(grown, "newcomers")
        // nothing known: exactly the fresh packing
        #expect(LevelLayout.make(sizes: sizes, aspect: 1.3, anchors: [Circle?](repeating: nil, count: 30)) == LevelLayout.make(sizes: sizes, aspect: 1.3))
    }
}
