import Testing
@testable import BubbleCore

@Suite("Up and Down walk the level in the order of its sort (owner request R33)")
struct FocusStepTests {
    @Test("Down with no focus lands on the first item, Up on the last")
    func fromNothing() {
        #expect(FocusMove.step(from: nil, count: 5, by: 1) == 0)
        #expect(FocusMove.step(from: nil, count: 5, by: -1) == 4)
        #expect(FocusMove.step(from: nil, count: 0, by: 1) == nil)
        #expect(FocusMove.step(from: 9, count: 5, by: 1) == 0)
    }

    @Test("the ends hold for the arrows; Tab goes around")
    func ends() {
        #expect(FocusMove.step(from: 0, count: 5, by: -1) == 0)
        #expect(FocusMove.step(from: 4, count: 5, by: 1) == 4)
        #expect(FocusMove.step(from: 2, count: 5, by: 1) == 3)
        #expect(FocusMove.step(from: 2, count: 5, by: -1) == 1)
        #expect(FocusMove.step(from: 4, count: 5, by: 1, wraps: true) == 0)
        #expect(FocusMove.step(from: 0, count: 5, by: -1, wraps: true) == 4)
        #expect(FocusMove.step(from: 0, count: 1, by: 1) == 0)
    }

    @Test("the order is the order of each sort: biggest, newest, oldest, by name")
    func followsTheSort() {
        let items = [
            LevelItem(id: 1, name: "beta", size: 30, mtime: 300),
            LevelItem(id: 2, name: "Alpha", size: 10, mtime: 100),
            LevelItem(id: 3, name: "gamma", size: 20, mtime: 200),
        ]
        func walk(_ sort: SortMode) -> [String] {
            let order = sort.order(items)
            var names: [String] = []
            var at: Int?
            for _ in items {
                at = FocusMove.step(from: at, count: order.count, by: 1)
                names.append(items[order[at!]].name)
            }
            return names
        }
        #expect(walk(.size) == ["beta", "gamma", "Alpha"])
        #expect(walk(.newest) == ["beta", "gamma", "Alpha"])
        #expect(walk(.oldest) == ["Alpha", "gamma", "beta"])
        #expect(walk(.name) == ["Alpha", "beta", "gamma"])
    }

    @Test("after going back the focus is on the folder that was left")
    func comingBack() {
        let names = ["Library", "Documents", "Downloads"]
        #expect(FocusMove.returning(from: ["Users", "me", "Documents"], to: ["Users", "me"], names: names) == 1)
        // from the top level back to the disk bubble: nothing to land on
        #expect(FocusMove.returning(from: ["Users"], to: [], names: ["Applications", "Users"]) == 1)
        // not a child of this level (a jump), or folded into "smaller items"
        #expect(FocusMove.returning(from: ["Users", "me", "a", "b"], to: ["Users", "me"], names: names) == nil)
        #expect(FocusMove.returning(from: ["Users", "other", "Documents"], to: ["Users", "me"], names: names) == nil)
        #expect(FocusMove.returning(from: ["Users", "me", "tiny"], to: ["Users", "me"], names: names) == nil)
        // Down goes on from there
        #expect(FocusMove.step(from: FocusMove.returning(from: ["Users", "me", "Documents"], to: ["Users", "me"], names: names), count: 3, by: 1) == 2)
    }
}
