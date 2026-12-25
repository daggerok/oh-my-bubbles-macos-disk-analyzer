import Foundation
import Testing
@testable import BubbleCore

private let MB: Int64 = 1 << 20

private func file(
    _ id: UInt64, _ allocated: Int64, logical: Int64? = nil, links: UInt32 = 1, linkID: UInt64? = nil,
    clone: UInt64? = nil, refs: UInt32 = 1, privateSize: Int64 = -1
) -> RawEntry {
    var entry = RawEntry()
    entry.kind = .file
    entry.fileID = id
    entry.linkID = linkID ?? id
    entry.linkCount = links
    entry.allocated = allocated
    entry.logical = logical ?? allocated
    entry.cloneID = clone ?? id
    entry.cloneRefCount = refs
    entry.privateSize = privateSize
    return entry
}

private func folder(_ id: UInt64, mount: Bool = false, dataless: Bool = false, device: Int32 = 0) -> RawEntry {
    var entry = RawEntry()
    entry.kind = .directory
    entry.fileID = id
    entry.isMountPoint = mount
    entry.isDataless = dataless
    entry.device = device
    return entry
}

private func batch(_ entries: [(String, RawEntry)]) -> DirectoryBatch {
    var batch = DirectoryBatch()
    for (name, entry) in entries { batch.append(entry, name: name) }
    return batch
}

private func builder() -> TreeBuilder { TreeBuilder(tree: FileTree(rootPath: "/root", rootName: "root")) }

@Suite struct TreeBuilderTests {
    @Test func sizeIsAllocatedNotLogical() {
        var b = builder()
        _ = b.commit(directory: 0, batch: batch([("Docker.raw", file(1, 144 * MB, logical: 926 * MB))]))
        #expect(b.tree.size[0] == 144 * MB)
        #expect(b.tree.logical[0] == 926 * MB)
        let node = b.tree.child(of: 0, named: "Docker.raw")!
        #expect(b.tree.size[Int(node)] == 144 * MB)
    }

    @Test func smallFilesFoldIntoOneRecord() {
        var b = builder()
        _ = b.commit(directory: 0, batch: batch([
            ("a", file(1, 100)), ("b", file(2, 200)), ("big", file(3, 2 * MB)),
        ]))
        #expect(b.tree.children(of: 0).count == 2)
        let aggregate = b.tree.children(of: 0).first { b.tree.flags(of: $0).contains(.aggregate) }!
        #expect(b.tree.size[Int(aggregate)] == 300)
        #expect(b.tree.items[Int(aggregate)] == 2)
        #expect(b.tree.size[0] == 2 * MB + 300)
        #expect(b.tree.items[0] == 3)
    }

    @Test func folderTotalsFollowEveryListing() {
        var b = builder()
        let top = b.commit(directory: 0, batch: batch([("sub", folder(10)), ("f", file(1, 3 * MB))]))
        #expect(top.count == 1)
        let deeper = b.commit(directory: top[0].node, batch: batch([("deep", folder(11)), ("g", file(2, 5 * MB))]))
        _ = b.commit(directory: deeper[0].node, batch: batch([("h", file(3, 7 * MB))]))
        #expect(b.tree.size[0] == 15 * MB)
        #expect(b.tree.size[Int(top[0].node)] == 12 * MB)
        #expect(b.tree.size[Int(deeper[0].node)] == 7 * MB)
        #expect(b.tree.components(of: deeper[0].node) == ["sub", "deep"])
        #expect(b.tree.resolve(["sub", "deep"]).node == deeper[0].node)
        #expect(b.tree.resolve(["sub", "gone", "x"]).matched == 1)
    }

    @Test func hardLinkedInodeIsCountedOnceAtTheLowestLinkID() {
        // the same picture whichever link is seen first
        for order in [[0, 1, 2], [2, 1, 0], [1, 2, 0]] {
            var b = builder()
            let dirs = b.commit(directory: 0, batch: batch([("a", folder(10)), ("b", folder(11)), ("c", folder(12))]))
            let links: [UInt64] = [50, 60, 70]
            for index in order {
                _ = b.commit(directory: dirs[index].node, batch: batch([
                    ("link", file(7, 4 * MB, links: 3, linkID: links[index])),
                ]))
            }
            #expect(b.tree.size[0] == 4 * MB)
            #expect(dirs.map { b.tree.size[Int($0.node)] } == [4 * MB, 0, 0])
            let owner = b.tree.child(of: dirs[0].node, named: "link")!
            #expect(b.tree.flags(of: owner).contains(.hardLink))
        }
    }

    @Test func hardLinksInOneFolderAreCountedOnce() {
        var b = builder()
        _ = b.commit(directory: 0, batch: batch([
            ("second", file(7, 4 * MB, links: 2, linkID: 90)), ("first", file(7, 4 * MB, links: 2, linkID: 80)),
        ]))
        #expect(b.tree.size[0] == 4 * MB)
        #expect(b.tree.size[Int(b.tree.child(of: 0, named: "first")!)] == 4 * MB)
        #expect(b.tree.size[Int(b.tree.child(of: 0, named: "second")!)] == 0)
    }

    @Test func smallHardLinksInOneFolderAreCountedOnce() {
        var b = builder()
        _ = b.commit(directory: 0, batch: batch([
            ("second", file(7, 4096, links: 2, linkID: 90)), ("first", file(7, 4096, links: 2, linkID: 80)),
        ]))
        #expect(b.tree.size[0] == 4096)
    }

    @Test func cloneGroupIsCountedOnceAtTheLowestFileID() {
        // 124 copies of one 10 MB file: one real bubble, the rest show nothing of their own
        for reversed in [false, true] {
            var b = builder()
            let names = (0..<124).map { "copy\($0)" }
            let dirs = b.commit(directory: 0, batch: batch(names.enumerated().map { ($1, folder(UInt64(1000 + $0))) }))
            let order = reversed ? Array(dirs.indices.reversed()) : Array(dirs.indices)
            for index in order {
                _ = b.commit(directory: dirs[index].node, batch: batch([
                    ("Chrome", file(UInt64(500 + index), 10 * MB, clone: 42, refs: 124)),
                ]))
            }
            #expect(b.tree.size[0] == 10 * MB)
            #expect(b.tree.size[Int(dirs[0].node)] == 10 * MB)
            #expect(b.tree.size[Int(dirs[77].node)] == 0)
            #expect(b.tree.logical[0] == 124 * 10 * MB)
            let copy = b.tree.child(of: dirs[77].node, named: "Chrome")!
            #expect(b.tree.flags(of: copy).contains(.clone))
        }
    }

    @Test func cloneKeepsItsPrivateBytesWhenMeasured() {
        var b = builder()
        _ = b.commit(directory: 0, batch: batch([
            ("original", file(1, 10 * MB, clone: 42, refs: 2, privateSize: 0)),
            ("changed", file(2, 12 * MB, clone: 42, refs: 2, privateSize: 2 * MB)),
        ]))
        #expect(b.tree.size[Int(b.tree.child(of: 0, named: "original")!)] == 10 * MB)
        #expect(b.tree.size[Int(b.tree.child(of: 0, named: "changed")!)] == 2 * MB)
        #expect(b.tree.size[0] == 12 * MB)
    }

    @Test func fileNobodyClonedIsNotAGroup() {
        var b = builder()
        _ = b.commit(directory: 0, batch: batch([("a", file(1, 3 * MB, clone: 9)), ("b", file(2, 3 * MB, clone: 9))]))
        #expect(b.tree.size[0] == 6 * MB)
    }

    @Test func otherVolumesAndICloudFoldersAreNotEntered() {
        var b = TreeBuilder(tree: FileTree(rootPath: "/root", rootName: "root"), device: 5)
        let descents = b.commit(directory: 0, batch: batch([
            ("Volumes", folder(1, mount: true, device: 5)), ("usb", folder(2, device: 6)),
            ("iCloud", folder(3, dataless: true, device: 5)), ("Users", folder(4, device: 5)),
        ]))
        #expect(descents.count == 1)
        #expect(b.tree.name(of: descents[0].node) == "Users")
        #expect(b.tree.flags(of: b.tree.child(of: 0, named: "usb")!).contains(.mountPoint))
        #expect(b.tree.flags(of: b.tree.child(of: 0, named: "iCloud")!).contains(.dataless))
    }

    @Test func unreadableFolderIsCountedNotHidden() {
        var b = builder()
        let dirs = b.commit(directory: 0, batch: batch([("secret", folder(1))]))
        b.fail(directory: dirs[0].node)
        #expect(b.tree.flags(of: dirs[0].node).contains(.unreadable))
        #expect(b.tree.unreadableCount == 1)
    }

    @Test func cacheRoundTrip() throws {
        var b = builder()
        let dirs = b.commit(directory: 0, batch: batch([("sub", folder(10)), ("f", file(1, 3 * MB)), ("s", file(2, 10))]))
        _ = b.commit(directory: dirs[0].node, batch: batch([("кириллица.bin", file(3, 5 * MB))]))
        b.finish(at: 1_800_000_000)
        let data = b.tree.encoded()
        let decoded = try #require(FileTree(decoding: data))
        #expect(decoded == b.tree)
        #expect(decoded.name(of: decoded.resolve(["sub", "кириллица.bin"]).node) == "кириллица.bin")
        #expect(FileTree(decoding: data.dropLast(3)) == nil)
        #expect(FileTree(decoding: Data([1, 2, 3])) == nil)
        var damaged = data
        damaged[4] = 99
        #expect(FileTree(decoding: damaged) == nil)
    }

    @Test("a cache with a loop is not taken: a walk over it would never end")
    func cacheWithALoop() {
        var b = builder()
        let dirs = b.commit(directory: 0, batch: batch([("sub", folder(10))]))
        _ = b.commit(directory: dirs[0].node, batch: batch([("f", file(1, MB))]))
        b.finish(at: 1_800_000_000)
        let sub = Int(dirs[0].node)
        let inner = Int(b.tree.childStart[sub])

        var ownParent = b.tree
        ownParent.parent[sub] = UInt32(sub)
        #expect(FileTree(decoding: ownParent.encoded()) == nil)

        var listsItself = b.tree
        listsItself.childStart[sub] = UInt32(sub)
        #expect(FileTree(decoding: listsItself.encoded()) == nil)

        var listsTheRoot = b.tree
        listsTheRoot.childStart[sub] = 0
        #expect(FileTree(decoding: listsTheRoot.encoded()) == nil)

        // not listed by anyone, but walking up from it goes round
        var leftover = b.tree
        leftover.childStart[sub] = FileTree.none
        leftover.childCount[sub] = 0
        leftover.parent[inner] = UInt32(inner)
        #expect(FileTree(decoding: leftover.encoded()) == nil)
    }
}

@Suite struct PathDisplayTests {
    let links = PathDisplay.firmlinks(parsing: "/Users\tUsers\n/Applications\tApplications\n/usr/local\tusr/local\n")

    @Test func firmlinkedFoldersLoseTheDataPrefix() {
        #expect(links == ["/Users", "/Applications", "/usr/local"])
        #expect(PathDisplay.friendly("/System/Volumes/Data/Users/me/x", firmlinks: links) == "/Users/me/x")
        #expect(PathDisplay.friendly("/System/Volumes/Data/Applications", firmlinks: links) == "/Applications")
        #expect(PathDisplay.friendly("/System/Volumes/Data/usr/local/bin", firmlinks: links) == "/usr/local/bin")
    }

    @Test func otherFoldersKeepTheRealPath() {
        #expect(PathDisplay.friendly("/System/Volumes/Data/.Spotlight-V100", firmlinks: links) == "/System/Volumes/Data/.Spotlight-V100")
        #expect(PathDisplay.friendly("/System/Volumes/Data/Usersx", firmlinks: links) == "/System/Volumes/Data/Usersx")
        #expect(PathDisplay.friendly("/tmp/x", firmlinks: links) == "/tmp/x")
    }

    @Test func join() {
        #expect(PathDisplay.join("/a", ["b", "c"]) == "/a/b/c")
        #expect(PathDisplay.join("/", ["b"]) == "/b")
        #expect(PathDisplay.join("/a", []) == "/a")
    }

    @Test func limitedModeSkipsProtectedHomeFolders() {
        let skipped = LimitedMode.skippedFolders(home: "/Users/me")
        #expect(skipped.contains("/Users/me/Documents"))
        #expect(skipped.contains("/Users/me/Library/Mail"))
        #expect(!skipped.contains("/Users/me/Library/Caches"))
    }
}
