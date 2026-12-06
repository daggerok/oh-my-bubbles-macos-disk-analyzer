import Testing
@testable import BubbleCore

@Suite("Splash timeline")
struct SplashTimelineTests {
    @Test("starts as the parent level and ends as the opened folder")
    func ends() {
        let start = SplashTimeline.mass(0), end = SplashTimeline.mass(1)
        #expect(start.grow == 0 && start.drain == 0 && start.wobble == 0 && start.plain == 0)
        #expect(end.grow == 1 && end.drain == 1 && end.blend == 0)
        #expect(SplashTimeline.ring(0) == 0 && SplashTimeline.ring(1) == 1)
        #expect(SplashTimeline.neighbour(0) == SplashTimeline.Neighbour(move: 0, alpha: 1))
        #expect(SplashTimeline.neighbour(1).alpha == 0)
        for delay in [Float(0), 0.06, SplashTimeline.stagger] {
            let first = SplashTimeline.drop(0, delay: delay), last = SplashTimeline.drop(1, delay: delay)
            #expect(first.alpha == 0 && first.size == 0 && first.label == 0)
            #expect(abs(last.size - 1) < 0.0001 && last.alpha == 1 && last.tint == 1 && last.label == 1 && last.wobble == 0)
        }
        #expect(SplashTimeline.inside(0) == 0 && SplashTimeline.inside(1) == 1)
    }

    @Test("the water reaches the corners before the drops show, and is gone before they are full size")
    func order() {
        #expect(SplashTimeline.mass(0.45).grow == 1)
        #expect(SplashTimeline.mass(0.42).drain == 0)
        #expect(SplashTimeline.drop(0.34, delay: 0).alpha == 0)
        // at the handover the water is gone and nothing joins the drops any more: they are plain circles
        let handover = SplashTimeline.mass(SplashTimeline.handover)
        #expect(handover.drain == 1 && handover.blend == 0)
        #expect(SplashTimeline.mass(0.55).blend > 0 && SplashTimeline.mass(0.55).drain > 0 && SplashTimeline.mass(0.55).drain < 1)
        #expect(SplashTimeline.ring(SplashTimeline.handover) == 0)
        let middle = SplashTimeline.drop(0.6, delay: 0)
        #expect(middle.alpha == 1 && abs(middle.size - SplashTimeline.dropSize) < 0.0001)
        #expect(SplashTimeline.drop(0.7, delay: 0).label == 0)
    }

    @Test("a drop goes a little over its size and settles")
    func overshoot() {
        let sizes = stride(from: Float(0.6), through: 1, by: 0.01).map { SplashTimeline.drop($0, delay: 0).size }
        let top = sizes.max() ?? 0
        #expect(top > 1.02 && top < 1.15)
    }

    @Test("the four moments of the owner's check differ")
    func moments() {
        let shots = [Float(0.2), 0.45, 0.7, 1].map { u in
            [SplashTimeline.mass(u).grow, SplashTimeline.mass(u).drain, SplashTimeline.drop(u, delay: 0).size, SplashTimeline.drop(u, delay: 0).alpha]
        }
        for first in shots.indices { for second in shots.indices where first < second { #expect(shots[first] != shots[second]) } }
    }

    @Test("bigger children start first")
    func delays() {
        let result = SplashTimeline.delays(radii: [0.2, 0.5, 0.1])
        #expect(result[1] == 0 && result[2] == SplashTimeline.stagger && result[0] > 0 && result[0] < SplashTimeline.stagger)
        #expect(SplashTimeline.delays(radii: [0.4]) == [0])
        #expect(SplashTimeline.delays(radii: []).isEmpty)
    }

    @Test("going inside takes less time than going back, and not less than a look needs")
    func goingInsideIsQuicker() {
        #expect(SplashTimeline.duration(entering: false) == SplashTimeline.duration)
        #expect(SplashTimeline.duration(entering: true) < SplashTimeline.duration(entering: false))
        #expect(SplashTimeline.duration(entering: true) >= 0.45)
    }
}
