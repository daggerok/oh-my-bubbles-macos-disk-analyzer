import Testing
@testable import BubbleCore

@Suite("Change plan")
struct ChangePlanTests {
    let data = "/System/Volumes/Data"

    @Test("an event path becomes components below the scan root")
    func components() {
        #expect(ChangePlan.components(of: "/System/Volumes/Data/Users/me/Downloads", root: data, dataVolume: data) == ["Users", "me", "Downloads"])
        #expect(ChangePlan.components(of: "/Users/me/Downloads", root: data, dataVolume: data) == ["Users", "me", "Downloads"])
        #expect(ChangePlan.components(of: data, root: data, dataVolume: data) == [])
        #expect(ChangePlan.components(of: "/System/Volumes/Preboot/x", root: data, dataVolume: data) == nil)
        #expect(ChangePlan.components(of: "/Users/me/work/src", root: "/Users/me/work", dataVolume: data) == ["src"])
        #expect(ChangePlan.components(of: "/Users/me/workshop", root: "/Users/me/work", dataVolume: data) == nil)
        #expect(ChangePlan.components(of: "/Users/other", root: "/Users/me/work", dataVolume: data) == nil)
    }

    @Test("noise is left out")
    func noise() {
        let id = "io.github.daggerok.ohmybubbles"
        #expect(ChangePlan.isNoise(["private", "var", "folders", "ab", "T"], bundleID: id))
        #expect(ChangePlan.isNoise(["Users", "me", "Library", "Caches", id], bundleID: id))
        #expect(ChangePlan.isNoise([".fseventsd"], bundleID: id))
        #expect(!ChangePlan.isNoise(["Users", "me", "Downloads"], bundleID: id))
        #expect(!ChangePlan.isNoise(["private", "etc"], bundleID: id))
    }

    @Test("a folder inside another folder of the list is covered by it")
    func covered() {
        let plan = ChangePlan.folders([["a", "b"], ["a", "b", "c"], ["a", "b", "c", "d"], ["x"], ["x"]])
        #expect(plan == [["x"], ["a", "b"]])
        #expect(ChangePlan.folders([[], ["a"]]) == [[]])
        #expect(ChangePlan.folders([]).isEmpty)
    }

    @Test("a long list gives way to parents")
    func capped() {
        var changed = Set<[String]>()
        for folder in 0..<10 { for leaf in 0..<30 { changed.insert(["home", "f\(folder)", "leaf\(leaf)"]) } }
        let plan = ChangePlan.folders(changed, limit: 48)
        #expect(plan.count == 10)
        #expect(plan.allSatisfy { $0.count == 2 })
        // every changed folder is still inside something that will be read
        for path in changed { #expect(plan.contains { path.starts(with: $0) }) }
        #expect(ChangePlan.folders(changed, limit: 5) == [["home"]])
    }
}

@Suite("Change plan steps")
struct ChangePlanStepTests {
    /// home (100 000 files) holds work (20 000) with app (300) and lib (9 000), and notes (40)
    private func files(_ path: [String]) -> Int? {
        switch path {
        case []: 500_000
        case ["home"]: 100_000
        case ["home", "work"]: 20_000
        case ["home", "work", "app"]: 300
        case ["home", "work", "app", "src"]: 200
        case ["home", "work", "lib"]: 9_000
        case ["home", "notes"]: 40
        default: nil
        }
    }

    @Test("a small folder is read in full, a big one only its own list")
    func bySize() {
        let plan = ChangePlan.plan(.init(folders: [["home"], ["home", "notes"], ["home", "work", "lib"]]), files: files)
        #expect(plan == [
            ChangePlan.Step(path: ["home"], shallow: true), ChangePlan.Step(path: ["home", "notes"], shallow: false),
            ChangePlan.Step(path: ["home", "work", "lib"], shallow: true),
        ])
    }

    @Test("what lies inside a folder read in full is not read twice")
    func covered() {
        let plan = ChangePlan.plan(.init(folders: [["home", "work", "app"], ["home", "work", "app", "src"]]), files: files)
        #expect(plan == [ChangePlan.Step(path: ["home", "work", "app"], shallow: false)])
    }

    @Test("a folder the picture does not know is found through its nearest known parent")
    func unknown() {
        #expect(ChangePlan.plan(.init(folders: [["home", "work", "new", "deep"]]), files: files) == [ChangePlan.Step(path: ["home", "work"], shallow: true)])
        #expect(ChangePlan.plan(.init(folders: [["home", "notes", "new"]]), files: files) == [ChangePlan.Step(path: ["home", "notes"], shallow: false)])
        #expect(ChangePlan.plan(.init(folders: [[]]), files: files) == [ChangePlan.Step(path: [], shallow: true)])
    }

    @Test("a folder macOS wants read with everything below is read in full whatever its size")
    func whole() {
        #expect(ChangePlan.plan(.init(whole: [["home", "work"]]), files: files) == [ChangePlan.Step(path: ["home", "work"], shallow: false)])
        // it covers what was reported inside it, the big folder above keeps its own step
        let plan = ChangePlan.plan(.init(folders: [["home"], ["home", "work", "lib"]], whole: [["home", "work"]]), files: files)
        #expect(plan == [ChangePlan.Step(path: ["home"], shallow: true), ChangePlan.Step(path: ["home", "work"], shallow: false)])
        // reported both ways: in full wins
        #expect(ChangePlan.plan(.init(folders: [["home", "work"]], whole: [["home", "work"]]), files: files)
            == [ChangePlan.Step(path: ["home", "work"], shallow: false)])
        // not in the picture: the list of its parent shows it as new, and a new folder is read in full
        #expect(ChangePlan.plan(.init(whole: [["home", "work", "new"]]), files: files) == [ChangePlan.Step(path: ["home", "work"], shallow: true)])
    }
}
