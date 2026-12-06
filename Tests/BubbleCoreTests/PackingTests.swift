import Foundation
import Testing
@testable import BubbleCore

/// Same numbers on every run
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// File sizes look like this: a few huge ones and a long tail
private func sizes(_ count: Int, seed: UInt64 = 7) -> [Int64] {
    var generator = Seeded(state: seed)
    return (0..<count).map { _ in Int64(pow(10, Double.random(in: 3...10, using: &generator))) }
}

private func overlaps(_ circles: [Circle]) -> Int {
    var found = 0
    for first in circles.indices {
        for second in circles.indices where second > first {
            let a = circles[first], b = circles[second]
            let distance = ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
            if distance < (a.r + b.r) * (1 - 1e-5) { found += 1 }
        }
    }
    return found
}

@Suite struct CirclePackerTests {
    @Test func noTwoCirclesOverlap() {
        for seed in [1, 2, 3] as [UInt64] {
            let radii = sizes(400, seed: seed).sorted(by: >).map { Double($0).squareRoot() }
            #expect(overlaps(CirclePacker.pack(radii)) == 0)
        }
        // unsorted input (sort by name or date) must hold too
        #expect(overlaps(CirclePacker.pack(sizes(400).map { Double($0).squareRoot() })) == 0)
        #expect(overlaps(CirclePacker.pack([Double](repeating: 1, count: 300))) == 0)
    }

    @Test func smallCounts() {
        #expect(CirclePacker.pack([]).isEmpty)
        #expect(CirclePacker.pack([3]) == [Circle(x: 0, y: 0, r: 3)])
        let two = CirclePacker.pack([3, 1])
        #expect(two[1].x == 4)
        let three = CirclePacker.pack([3, 2, 1])
        #expect(overlaps(three) == 0)
    }

    @Test func firstCirclesDoNotDependOnLaterOnes() {
        let radii = sizes(300).sorted(by: >).map { Double($0).squareRoot() }
        let all = CirclePacker.pack(radii)
        let prefix = CirclePacker.pack(Array(radii.prefix(12)))
        #expect(Array(all.prefix(12)) == prefix)
    }

    @Test func sameInputSameOutput() {
        let radii = sizes(250).map { Double($0).squareRoot() }
        #expect(CirclePacker.pack(radii) == CirclePacker.pack(radii))
    }

    @Test func encloseHoldsEverythingAndIsTight() {
        let pair = CirclePacker.enclose([Circle(x: -1, y: 0, r: 1), Circle(x: 1, y: 0, r: 1)])
        #expect(abs(pair.r - 2) < 0.02)
        let circles = CirclePacker.pack(sizes(300).sorted(by: >).map { Double($0).squareRoot() })
        let outer = CirclePacker.enclose(circles)
        for circle in circles {
            let distance = ((circle.x - outer.x) * (circle.x - outer.x) + (circle.y - outer.y) * (circle.y - outer.y)).squareRoot()
            #expect(distance + circle.r <= outer.r * (1 + 1e-9))
        }
        // a packed cluster fills well over half of its circle
        let area = circles.reduce(0) { $0 + $1.r * $1.r }
        #expect(area / (outer.r * outer.r) > 0.6)
    }

    @Test func tenThousandCirclesAreFast() {
        let radii = sizes(10_000).sorted(by: >).map { Double($0).squareRoot() }
        let started = Date()
        let circles = CirclePacker.pack(radii)
        _ = CirclePacker.enclose(circles)
        // a debug build on a busy runner; a release build packs these in a fraction of a second (docs/benchmarks.md)
        #expect(Date().timeIntervalSince(started) < 20)
        #expect(circles.count == 10_000)
    }
}

@Suite struct LevelLayoutTests {
    @Test func biggestIsInTheMiddle() {
        let input = sizes(200)
        let layout = LevelLayout.make(sizes: input)
        let biggest = input.indices.max { input[$0] < input[$1] }!
        func distance(_ bubble: LevelLayout.Bubble) -> Double {
            (bubble.circle.x * bubble.circle.x + bubble.circle.y * bubble.circle.y).squareRoot()
        }
        #expect(layout.bubbles.first?.index == biggest)
        let closest = layout.bubbles.min { distance($0) < distance($1) }!
        #expect(closest.index == biggest)
        #expect(distance(closest) < closest.circle.r)
    }

    @Test func areaIsProportionalToSize() {
        let input: [Int64] = [900, 400, 100, 100, 25]
        let layout = LevelLayout.make(sizes: input, minRadius: 0)
        let unit = layout.bubbles.first { $0.index == 2 }!.circle.r
        for bubble in layout.bubbles {
            let expected = (Double(input[bubble.index]) / 100).squareRoot()
            #expect(abs(bubble.circle.r / unit - expected) < 1e-9)
        }
        #expect(layout.aggregate == nil)
        #expect(layout.folded.isEmpty)
    }

    @Test func everythingStaysInsideTheUnitCircle() {
        let layout = LevelLayout.make(sizes: sizes(500))
        for circle in layout.bubbles.map(\.circle) + [layout.aggregate].compactMap({ $0 }) {
            #expect((circle.x * circle.x + circle.y * circle.y).squareRoot() + circle.r <= 1 + 1e-9)
        }
        #expect(overlaps(layout.bubbles.map(\.circle) + [layout.aggregate].compactMap { $0 }) == 0)
    }

    @Test func atMostTheLimitAndNothingTooSmall() {
        let input = sizes(3000)
        let layout = LevelLayout.make(sizes: input, limit: 250, minRadius: 0.012)
        #expect(layout.bubbles.count <= 250)
        #expect(layout.bubbles.allSatisfy { $0.circle.r >= 0.012 })
        #expect(layout.bubbles.count + layout.folded.count == 3000)
        #expect(layout.aggregate != nil)
        #expect(layout.foldedSize == layout.folded.reduce(0) { $0 + input[$1] })
        // the folded ones are the smallest
        let smallestShown = layout.bubbles.map { input[$0.index] }.min()!
        #expect(layout.folded.allSatisfy { input[$0] <= smallestShown })
    }

    @Test func limitAlone() {
        let layout = LevelLayout.make(sizes: [Int64](repeating: 1000, count: 300), limit: 250, minRadius: 0)
        #expect(layout.bubbles.count == 250)
        #expect(layout.folded.count == 50)
        #expect(layout.foldedSize == 50_000)
    }

    @Test func foldedFromTheStart() {
        let layout = LevelLayout.make(sizes: [1_000_000, 500_000], extraFoldedSize: 300, hasExtraFolded: true)
        #expect(layout.bubbles.count == 2)
        #expect(layout.foldedSize == 300)
        // tiny, but still big enough to click
        #expect((layout.aggregate?.r ?? 0) >= 0.012)
    }

    @Test func emptyOneAndZeroSizes() {
        #expect(LevelLayout.make(sizes: []).bubbles.isEmpty)
        let one = LevelLayout.make(sizes: [5])
        #expect(one.bubbles.count == 1)
        #expect(abs(one.bubbles[0].circle.r - 1) < 1e-9)
        // items without bytes of their own (clones) are folded when others have a size
        let mixed = LevelLayout.make(sizes: [100, 0, 0])
        #expect(mixed.bubbles.count == 1)
        #expect(mixed.folded == [1, 2])
        // and get equal bubbles when nothing has a size
        let empty = LevelLayout.make(sizes: [0, 0, 0])
        #expect(empty.bubbles.count == 3)
        #expect(Set(empty.bubbles.map { ($0.circle.r * 1e6).rounded() }).count == 1)
    }

    @Test func orderDecidesWhoIsInTheMiddle() {
        let input: [Int64] = [100, 900, 400]
        let layout = LevelLayout.make(sizes: input, order: [2, 0, 1], minRadius: 0)
        #expect(layout.bubbles.map(\.index) == [2, 0, 1])
    }
}

@Suite struct SmallPureTests {
    @Test func labelsByRadius() {
        #expect(LabelFit.fit(radius: 10) == nil)
        #expect(LabelFit.fit(radius: 25)?.showsName == false)
        let big = LabelFit.fit(radius: 200)!
        #expect(big.showsName)
        #expect(big.fontSize == 17)
        #expect(big.width < 400)
        let medium = LabelFit.fit(radius: 32)!
        #expect(medium.fontSize == 10)
        #expect(medium.width < 64)
    }

    @Test("back, Delete and a click outside are each undone by forward (owner request R30)")
    func leavingAFolderCanBeUndone() {
        // opened one by one: up is a plain step back
        var history = History("disk")
        history.visit("top")
        history.visit("Users")
        history.back()
        #expect(history.current == "top")
        history.forward()
        #expect(history.current == "Users")
        history.up(to: "top")
        #expect(history.current == "top" && history.places == ["disk", "top", "Users"])
        history.forward()
        #expect(history.current == "Users")

        // reached by a jump: the parent is not the place before, forward still returns into the folder
        var jumped = History("disk")
        jumped.visit("a/b/c")
        jumped.up(to: "a/b")
        #expect(jumped.current == "a/b")
        jumped.up(to: "a")
        #expect(jumped.current == "a" && jumped.places == ["disk", "a", "a/b", "a/b/c"])
        jumped.forward()
        #expect(jumped.current == "a/b")
        jumped.forward()
        #expect(jumped.current == "a/b/c" && !jumped.canGoForward)

        // up, then another folder: the way forward is gone, as in a browser
        jumped.up(to: "a/b")
        jumped.visit("a/b/other")
        #expect(jumped.places == ["disk", "a", "a/b", "a/b/other"] && !jumped.canGoForward)
        jumped.up(to: "a/b/other")
        #expect(jumped.current == "a/b/other")
    }

    @Test func historyWorksLikeABrowser() {
        var history = History("disk")
        #expect(!history.canGoBack)
        history.visit("top")
        history.visit("Users")
        history.visit("Users")
        #expect(history.places == ["disk", "top", "Users"])
        let wentBack = history.back()
        #expect(wentBack)
        #expect(history.current == "top")
        let wentForward = history.forward()
        let wentTooFar = history.forward()
        #expect(wentForward)
        #expect(!wentTooFar)
        history.back()
        history.back()
        history.visit("Applications")
        #expect(history.places == ["disk", "Applications"])
        #expect(!history.canGoForward)
        history.replaceCurrent("gone")
        #expect(history.current == "gone")
    }

    @Test func kindsByExtension() {
        #expect(FileKind(name: "movie.MP4") == .video)
        #expect(FileKind(name: "Docker.raw") == .archive)
        #expect(FileKind(name: "Xcode.app") == .app)
        #expect(FileKind(name: "archive.tar.gz") == .archive)
        #expect(FileKind(name: ".zshrc") == .other)
        #expect(FileKind(name: "README") == .other)
    }

    @Test func sortOrders() {
        let items = [
            LevelItem(id: 1, name: "beta", size: 10, mtime: 300),
            LevelItem(id: 2, name: "Alpha", size: 30, mtime: 100),
            LevelItem(id: 3, name: "gamma", size: 20, mtime: 200),
        ]
        #expect(SortMode.size.order(items) == [1, 2, 0])
        #expect(SortMode.newest.order(items) == [0, 2, 1])
        #expect(SortMode.oldest.order(items) == [1, 2, 0])
        #expect(SortMode.name.order(items) == [1, 0, 2])
    }

    @Test func levelItemsComeFromTheTree() {
        var builder = TreeBuilder(tree: FileTree(rootPath: "/r", rootName: "r"))
        var batch = DirectoryBatch()
        func add(_ name: String, _ kind: RawEntry.Kind, id: UInt64, bytes: Int64) {
            var entry = RawEntry()
            entry.kind = kind
            entry.fileID = id
            entry.allocated = bytes
            entry.logical = bytes
            batch.append(entry, name: name)
        }
        add("folder", .directory, id: 5, bytes: 0)
        add("big.bin", .file, id: 6, bytes: 5 << 20)
        add("huge.bin", .file, id: 7, bytes: 9 << 20)
        add("tiny.txt", .file, id: 8, bytes: 10)
        _ = builder.commit(directory: 0, batch: batch)
        let level = builder.tree.level(of: 0)
        #expect(level.map(\.name) == ["folder", "big.bin", "huge.bin", ""])
        #expect(level[0].canOpen)
        #expect(!level[1].canOpen)
        #expect(level[3].flags.contains(.aggregate))
        #expect(level[3].id == LevelItem.rootID | LevelItem.aggregateBit)
        #expect(Set(level.map(\.id)).count == 4)
        #expect(builder.tree.biggestChildren(of: 0, limit: 2).map(\.id) == [7, 6])
    }
}

/// A level below the disk spreads over the whole canvas rectangle (owner request R20)
@Suite struct RectangleLayoutTests {
    private func sizes(_ count: Int, seed: UInt64 = 7) -> [Int64] {
        var state = seed
        return (0..<count).map { _ in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int64(1 + (state >> 40) % 5000) * 1000
        }
    }

    @Test(arguments: [1.0, 1.6, 2.4, 0.6])
    func bubblesStayInsideTheRectangleAndDoNotOverlap(aspect: Double) {
        let layout = LevelLayout.make(sizes: sizes(120), limit: 250, minRadius: 0, aspect: aspect)
        let circles = layout.bubbles.map(\.circle)
        #expect(circles.count == 120)
        for circle in circles {
            #expect(abs(circle.x) + circle.r <= aspect + 1e-6)
            #expect(abs(circle.y) + circle.r <= 1 + 1e-6)
        }
        for first in circles.indices {
            for second in circles.indices where second > first {
                let dx = circles[first].x - circles[second].x, dy = circles[first].y - circles[second].y
                #expect((dx * dx + dy * dy).squareRoot() >= circles[first].r + circles[second].r - 1e-6)
            }
        }
    }

    @Test(arguments: [1.0, 1.6, 2.4, 0.6])
    func theClusterFillsTheRectangleInBothDirections(aspect: Double) {
        let circles = LevelLayout.make(sizes: sizes(200), limit: 250, minRadius: 0, aspect: aspect).bubbles.map(\.circle)
        let width = (circles.map { $0.x + $0.r }.max() ?? 0) - (circles.map { $0.x - $0.r }.min() ?? 0)
        let height = (circles.map { $0.y + $0.r }.max() ?? 0) - (circles.map { $0.y - $0.r }.min() ?? 0)
        // one direction touches both edges, the other comes close: the oval follows the shape of the window
        #expect(max(width / (2 * aspect), height / 2) > 0.999)
        #expect(min(width / (2 * aspect), height / 2) > 0.8)
    }

    @Test func theBiggestIsNearestToTheCenter() {
        let all = sizes(80)
        let layout = LevelLayout.make(sizes: all, limit: 250, minRadius: 0, aspect: 1.6)
        let biggest = all.indices.max { all[$0] < all[$1] }!
        let first = layout.bubbles.first { $0.index == biggest }!.circle
        let distance = (first.x * first.x + first.y * first.y).squareRoot()
        // its circle covers the centre or lies right next to it
        #expect(distance < first.r * 1.5)
        #expect(layout.bubbles.first?.index == biggest)
    }

    @Test func areasStayProportionalToSizes() {
        let layout = LevelLayout.make(sizes: [400, 100, 100, 25], limit: 250, minRadius: 0, aspect: 2)
        let radius = Dictionary(uniqueKeysWithValues: layout.bubbles.map { ($0.index, $0.circle.r) })
        #expect(abs(radius[0]! / radius[1]! - 2) < 1e-9)
        #expect(abs(radius[1]! / radius[3]! - 2) < 1e-9)
    }

    @Test func oneAndTwoItemsFit() {
        let one = LevelLayout.make(sizes: [10], minRadius: 0, aspect: 1.6).bubbles
        #expect(one.count == 1)
        #expect(abs(one[0].circle.r - 1) < 1e-9)
        let two = LevelLayout.make(sizes: [10, 10], minRadius: 0, aspect: 2).bubbles.map(\.circle)
        #expect(two.count == 2)
        #expect(abs(two[0].r - 1) < 1e-9)
        #expect(LevelLayout.make(sizes: [], aspect: 1.6).bubbles.isEmpty)
    }

    @Test func smallItemsStillFoldIntoOneBubble() {
        var all = sizes(40)
        all.append(contentsOf: [Int64](repeating: 1, count: 300))
        let layout = LevelLayout.make(sizes: all, limit: 250, minRadius: 0.012, aspect: 1.6)
        #expect(layout.aggregate != nil)
        #expect(layout.bubbles.count < 250)
        #expect(layout.bubbles.allSatisfy { $0.circle.r >= 0.012 })
    }
}
