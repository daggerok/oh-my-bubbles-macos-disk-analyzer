import Testing
@testable import BubbleCore

@Suite("The first bubble and the level below share one frame")
struct RootRadiusTests {
    @Test("the root bubble reaches as far as a level of the same canvas does", arguments: [0.6, 1.0, 1.58, 2.4])
    func sameReach(aspect: Double) {
        let root = Circle(x: 0, y: 0, r: LevelLayout.rootRadius(aspect: aspect))
        #expect(abs(LevelLayout.reach(of: [root], aspect: aspect) - 1) < 1e-9)
        // a level with one huge folder, like Users on the owner's disk, and some small ones
        let level = LevelLayout.make(sizes: [900, 60, 30, 20, 10, 8, 5, 3], aspect: aspect)
        let reach = LevelLayout.reach(of: level.bubbles.map(\.circle) + (level.aggregate.map { [$0] } ?? []), aspect: aspect)
        #expect(reach <= 1 + 1e-6)
        #expect(reach >= 0.97, "the level stops at \(reach) of the frame")
    }

    @Test("a square canvas gives the full height, a narrow one its width")
    func radius() {
        #expect(LevelLayout.rootRadius(aspect: 1) == 1)
        #expect(LevelLayout.rootRadius(aspect: 1.6) == 1)
        #expect(LevelLayout.rootRadius(aspect: 0.5) == 0.5)
    }
}
