import Testing
@testable import BubbleCore

private let MB: Int64 = 1 << 20
private typealias Info = SelectionRules.Info

@Suite struct SelectionRulesTests {
    @Test func aFolderRuleSelectsItsChildren() {
        var rules = SelectionRules()
        rules.toggle(["a"], info: Info(size: 10 * MB))
        #expect(rules.state(of: ["a"]) == .selected)
        #expect(rules.state(of: ["a", "x"]) == .selected)
        #expect(rules.state(of: ["a", "deep", "y"]) == .selected)
        #expect(rules.state(of: ["b"]) == .none)
        #expect(rules.rules.count == 1)
        #expect(rules.total == 10 * MB)
    }

    @Test func excludingAChildMakesTheFolderPartial() {
        var rules = SelectionRules()
        rules.toggle(["a"], info: Info(size: 10 * MB))
        rules.toggle(["a", "x"], info: Info(size: 3 * MB))
        rules.toggle(["a", "deep", "y"], info: Info(size: 2 * MB))
        #expect(rules.state(of: ["a"]) == .partial)
        #expect(rules.state(of: ["a", "x"]) == .none)
        #expect(rules.state(of: ["a", "deep"]) == .partial)
        #expect(rules.state(of: ["a", "other"]) == .selected)
        #expect(rules.total == 5 * MB)
        #expect(rules.roots.map(\.path) == [["a"]])
        #expect(rules.exclusions(below: ["a"]) == [["a", "deep", "y"], ["a", "x"]])
        // checking the child again drops its rule instead of adding one
        rules.toggle(["a", "x"], info: Info(size: 3 * MB))
        #expect(rules.rules.count == 2)
        #expect(rules.total == 8 * MB)
    }

    @Test func aPartialFolderBecomesFullySelectedOnToggle() {
        var rules = SelectionRules()
        rules.toggle(["a", "x"], info: Info(size: 3 * MB))
        #expect(rules.state(of: ["a"]) == .partial)
        #expect(rules.state(of: []) == .partial)
        rules.toggle(["a"], info: Info(size: 10 * MB))
        #expect(rules.state(of: ["a"]) == .selected)
        #expect(rules.rules.count == 1)
        rules.toggle(["a"], info: Info(size: 10 * MB))
        #expect(rules.isEmpty)
    }

    @Test func itemsInDifferentFoldersAddUp() {
        var rules = SelectionRules()
        rules.toggle(["a", "x"], info: Info(size: 3 * MB))
        rules.toggle(["b", "z"], info: Info(size: 7 * MB))
        rules.toggle(["top"], info: Info(size: 2 * MB))
        #expect(rules.total == 12 * MB)
        #expect(rules.roots.map(\.path) == [["b", "z"], ["a", "x"], ["top"]])
    }

    @Test func reselectingInsideAnExclusionAlternates() {
        var rules = SelectionRules()
        rules.set(["a"], included: true, info: Info(size: 10 * MB))
        rules.set(["a", "deep"], included: false, info: Info(size: 5 * MB))
        rules.set(["a", "deep", "y"], included: true, info: Info(size: 2 * MB))
        #expect(rules.total == 7 * MB)
        #expect(rules.state(of: ["a", "deep", "y"]) == .selected)
        #expect(rules.state(of: ["a", "deep", "w"]) == .none)
        #expect(rules.roots.map(\.path) == [["a"], ["a", "deep", "y"]])
    }

    @Test func allChildrenCheckedSelectTheFolder() {
        var rules = SelectionRules()
        let sizes: [[String]: Int64] = [["a"]: 6 * MB, ["a", "x"]: 1 * MB, ["a", "y"]: 2 * MB, ["a", "z"]: 3 * MB]
        for name in ["x", "y", "z"] { rules.toggle(["a", name], info: Info(size: sizes[["a", name]]!)) }
        rules.tidy(childCount: { $0 == ["a"] ? 3 : nil }, info: { sizes[$0].map { Info(size: $0) } })
        #expect(rules.rules.count == 1)
        #expect(rules.state(of: ["a"]) == .selected)
        #expect(rules.total == 6 * MB)
        // all children unchecked again: nothing is left
        for name in ["x", "y", "z"] { rules.toggle(["a", name], info: Info(size: sizes[["a", name]]!)) }
        rules.tidy(childCount: { $0 == ["a"] ? 3 : nil }, info: { sizes[$0].map { Info(size: $0) } })
        #expect(rules.isEmpty)
        // an unknown number of children changes nothing
        rules.toggle(["a", "x"], info: Info(size: MB))
        rules.tidy(childCount: { _ in nil }, info: { _ in nil })
        #expect(rules.rules.count == 1)
    }

    @Test func refreshFollowsARescan() {
        var rules = SelectionRules()
        rules.toggle(["a"], info: Info(size: 10 * MB, fileID: 1))
        rules.toggle(["a", "x"], info: Info(size: 3 * MB, fileID: 2))
        rules.toggle(["gone"], info: Info(size: 4 * MB, fileID: 3))
        rules.refresh { path in
            path == ["a"] ? Info(size: 12 * MB, fileID: 1) : path == ["a", "x"] ? Info(size: 1 * MB, fileID: 2) : nil
        }
        #expect(rules.total == 11 * MB)
        #expect(rules.state(of: ["gone"]) == .none)
        #expect(rules.rules.count == 2)
    }

    @Test func thePlanKeepsExcludedItemsAndTheirFolders() {
        var rules = SelectionRules()
        rules.toggle(["a"], info: Info(size: 10 * MB))
        rules.toggle(["a", "x"], info: Info(size: 3 * MB))
        rules.toggle(["a", "deep", "y"], info: Info(size: 2 * MB))
        rules.toggle(["b"], info: Info(size: 7 * MB))
        let disk: [[String]: [String]] = [["a"]: ["x", "w", "deep", "small.txt"], ["a", "deep"]: ["y", "v"]]
        let plan = rules.plan { disk[$0] ?? [] }
        // b goes whole; a and a/deep stay, only what is still selected inside them goes, also files the scan folded
        #expect(plan == [["a", "deep", "v"], ["a", "small.txt"], ["a", "w"], ["b"]])
    }

    @Test func thePlanOfPlainPicksIsThePicks() {
        var rules = SelectionRules()
        rules.toggle(["a", "x"], info: Info(size: 3 * MB))
        rules.toggle(["top"], info: Info(size: 2 * MB))
        #expect(rules.plan { _ in [] } == [["a", "x"], ["top"]])
        rules.clear()
        #expect(rules.plan { _ in ["anything"] }.isEmpty)
    }

    @Test func theRootItselfIsNeverSelected() {
        var rules = SelectionRules()
        rules.toggle([], info: Info(size: 100 * MB))
        #expect(rules.isEmpty)
    }
}

@Suite struct FreedSpaceTests {
    private func file(_ id: UInt64, _ size: Int64, links: UInt32 = 1, clone: UInt64? = nil, refs: UInt32 = 1) -> RawEntry {
        var entry = RawEntry()
        entry.fileID = id
        entry.linkID = id
        entry.linkCount = links
        entry.allocated = size
        entry.logical = size
        entry.cloneID = clone ?? id
        entry.cloneRefCount = refs
        return entry
    }

    @Test func plainFilesFreeWhatTheyHold() {
        var freed = FreedSpace()
        freed.add(file(1, 3 * MB))
        freed.add(file(2, 5 * MB))
        #expect(freed.freed == 8 * MB)
        #expect(freed.kept == 0)
        #expect(freed.files == 2)
    }

    @Test func aCloneGroupFreesOnlyWhenEveryCopyGoes() {
        var freed = FreedSpace()
        // 3 clones of one 100 MB stream, 2 of them selected
        freed.add(file(10, 100 * MB, clone: 7, refs: 3))
        freed.add(file(11, 100 * MB, clone: 7, refs: 3))
        #expect(freed.freed == 0)
        #expect(freed.onDisk == 100 * MB)
        #expect(freed.kept == 100 * MB)
        freed.add(file(12, 100 * MB, clone: 7, refs: 3))
        #expect(freed.freed == 100 * MB)
        #expect(freed.kept == 0)
    }

    @Test func aHardLinkedFileFreesOnlyWhenAllNamesGo() {
        var freed = FreedSpace()
        freed.add(file(20, 40 * MB, links: 2))
        freed.add(file(1, 2 * MB))
        #expect(freed.freed == 2 * MB)
        #expect(freed.kept == 40 * MB)
        freed.add(file(20, 40 * MB, links: 2))
        #expect(freed.freed == 42 * MB)
    }

    @Test func foldersThemselvesCountNothing() {
        var freed = FreedSpace()
        var folder = RawEntry()
        folder.kind = .directory
        folder.allocated = 4096
        freed.add(folder)
        #expect(freed.freed == 0)
        #expect(freed.files == 0)
    }
}

@Suite struct FocusMoveTests {
    // middle, right, left, above (y grows downwards), far right
    let circles = [
        Circle(x: 0, y: 0, r: 0.3), Circle(x: 0.5, y: 0.05, r: 0.15), Circle(x: -0.5, y: 0, r: 0.15),
        Circle(x: 0.05, y: -0.5, r: 0.15), Circle(x: 0.85, y: 0, r: 0.1),
    ]

    @Test func withoutFocusTheMiddleBubbleIsTaken() {
        #expect(FocusMove.next(from: nil, in: circles, .right) == 0)
        #expect(FocusMove.next(from: nil, in: [], .right) == nil)
        #expect(FocusMove.next(from: 9, in: circles, .left) == 0)
    }

    @Test func arrowsMoveToTheNearestBubbleThatWay() {
        #expect(FocusMove.next(from: 0, in: circles, .right) == 1)
        #expect(FocusMove.next(from: 1, in: circles, .right) == 4)
        #expect(FocusMove.next(from: 0, in: circles, .left) == 2)
        #expect(FocusMove.next(from: 0, in: circles, .up) == 3)
        #expect(FocusMove.next(from: 4, in: circles, .left) == 1)
    }

    @Test func nothingThatWayKeepsTheFocus() {
        #expect(FocusMove.next(from: 0, in: circles, .down) == nil)
        #expect(FocusMove.next(from: 4, in: circles, .right) == nil)
        #expect(FocusMove.next(from: 0, in: [circles[0]], .left) == nil)
    }

    // MARK: duplicates

    private func twin(_ path: [String], _ id: UInt64) -> DuplicateFile { DuplicateFile(path: path, fileID: id, logical: 5 * MB, mtime: 100) }

    private func select(_ files: [DuplicateFile], keeping kept: DuplicateFile, in rules: inout SelectionRules) {
        rules.pick(files.filter { $0 != kept }.map { ($0, Info(size: 5 * MB, fileID: $0.fileID)) }, keeping: kept, info: Info(size: 5 * MB))
    }

    @Test func oneCopyStaysWhenTheKeptOneIsChangedAndTheOthersAreSelectedAgain() {
        let files = [twin(["x", "a"], 1), twin(["y", "b"], 2), twin(["z", "c"], 3)]
        for first in files {
            for second in files {
                var rules = SelectionRules()
                select(files, keeping: first, in: &rules)
                select(files, keeping: second, in: &rules)
                #expect(files.filter { !rules.isIncluded($0.path) } == [second])
                #expect(rules.total == 10 * MB)
                #expect(Set(rules.copies.values.map(\.kept.fileID)) == [second.fileID])
            }
        }
    }

    @Test func theKeptCopyLeavesASelectedFolder() {
        let files = [twin(["x", "a"], 1), twin(["y", "b"], 2)]
        var rules = SelectionRules()
        rules.set(["x"], included: true, info: Info(size: 20 * MB))
        select(files, keeping: files[0], in: &rules)
        #expect(rules.state(of: ["x"]) == .partial)
        #expect(rules.plan { $0 == ["x"] ? ["a", "other"] : [] } == [["x", "other"], ["y", "b"]])
        #expect(rules.mustBeUnchanged(toRemove: ["x", "other"]).isEmpty)
    }

    @Test func aPickedCopyRemembersWhatTheSearchSaw() {
        let files = [twin(["x", "a"], 1), twin(["y", "b"], 2), twin(["y", "c"], 3)]
        var rules = SelectionRules()
        select(files, keeping: files[0], in: &rules)
        #expect(rules.mustBeUnchanged(toRemove: ["y", "b"]) == [files[1], files[0]])
        // both children are in, so the folder takes over: it still answers for them, also after a rescan
        rules.tidy(childCount: { $0 == ["y"] ? 2 : nil }, info: { _ in Info(size: 10 * MB) })
        #expect(rules.rules.keys.sorted { $0.count < $1.count } == [["y"]])
        rules.refresh { _ in Info(size: 11 * MB) }
        #expect(rules.mustBeUnchanged(toRemove: ["y"]) == [files[1], files[0], files[2]])
        // the copy that stays was selected by hand as well: the user wants all of them gone
        var all = rules
        all.set(["x", "a"], included: true, info: Info(size: 5 * MB))
        #expect(all.mustBeUnchanged(toRemove: ["y"]) == [files[1], files[2]])
        // taken out by hand and put back: an ordinary pick
        rules.set(["y", "b"], included: false, info: Info(size: 5 * MB))
        rules.set(["y", "b"], included: true, info: Info(size: 5 * MB))
        #expect(rules.mustBeUnchanged(toRemove: ["y", "b"]).isEmpty)
        rules.clear()
        #expect(rules.copies.isEmpty)
    }
}
