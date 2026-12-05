import Testing
@testable import BubbleCore

@Suite("Duplicates")
struct DuplicatesTests {
    private let MB: Int64 = 1 << 20

    private func file(_ path: String, id: UInt64, size: Int64 = 5 << 20, time: UInt32 = 100, storage: UInt64 = 0) -> DuplicateFile {
        DuplicateFile(path: path.split(separator: "/").map(String.init), fileID: id, logical: size, mtime: time, storage: storage)
    }

    @Test("candidates are files of 1 MB or more that share their size with another file")
    func candidates() {
        let made = tree([
            .folder("a", 1, [.file("one.bin", 5 * MB, 1), .file("small.txt", 1000, 1), .file("lonely.bin", 7 * MB, 1)]),
            .folder("b", 1, [.file("two.bin", 5 * MB, 1), .file("three.bin", 5 * MB, 1), .file("small2.txt", 1000, 1)]),
        ])
        let groups = DuplicateFinder.candidates(in: made)
        #expect(groups.count == 1)
        #expect(Set(groups[0].map { $0.path.joined(separator: "/") }) == ["a/one.bin", "b/two.bin", "b/three.bin"])
        #expect(groups[0].allSatisfy { $0.logical == 5 * MB })
        #expect(DuplicateFinder.candidates(in: made, minSize: 10 * MB).isEmpty)
    }

    @Test("a group narrows by a hash; files without one and loners drop out")
    func refine() {
        let files = [file("a", id: 1), file("b", id: 2), file("c", id: 3), file("d", id: 4), file("e", id: 5)]
        let hashes: [UInt64: String] = [1: "x", 2: "y", 3: "x", 4: "z"]
        let groups = DuplicateFinder.refine(files) { hashes[$0.fileID] }
        #expect(groups.map { $0.map(\.fileID) } == [[1, 3]])
    }

    @Test("clones and hard links of one another already share their space and are never counted")
    func shared() {
        let links = DuplicateGroup(files: [file("a", id: 1, storage: 9), file("b", id: 2, storage: 9)])
        #expect(links.alreadyShared)
        #expect(links.reclaimable == 0)
        let mixed = DuplicateGroup(files: [file("a", id: 1, storage: 9), file("b", id: 2, storage: 9), file("c", id: 3, storage: 4), file("d", id: 4, storage: 5)])
        #expect(!mixed.alreadyShared)
        #expect(mixed.storages == 3)
        #expect(mixed.reclaimable == 2 * 5 * MB)
        #expect(DuplicateFinder.summary([links, mixed]).bytes == 10 * MB)
        #expect(DuplicateFinder.summary([links, mixed]).groups == 1)
        // biggest win first, the group that frees nothing last
        #expect(DuplicateFinder.sorted([links, mixed]).map(\.id) == ["a", "a"])
        #expect(DuplicateFinder.sorted([links, mixed]).first == mixed)
    }

    @Test("keep the newest, the oldest, the shortest path, or the picked one")
    func keep() {
        let group = DuplicateGroup(files: [
            file("Users/me/Documents/deep/folder/photo.jpg", id: 1, time: 300, storage: 1), file("Users/me/photo.jpg", id: 2, time: 200, storage: 2),
            file("Users/me/Downloads/photo copy.jpg", id: 3, time: 100, storage: 3),
        ])
        #expect(group.keeper(.newest)?.fileID == 1)
        #expect(group.keeper(.oldest)?.fileID == 3)
        #expect(group.keeper(.shortestPath)?.fileID == 2)
        #expect(group.others(.newest).map(\.fileID) == [2, 3])
        #expect(group.others(.newest, picked: ["Users", "me", "photo.jpg"]).map(\.fileID) == [1, 3])
        // a picked path that is not in the group falls back to the rule
        #expect(group.others(.oldest, picked: ["nowhere"]).map(\.fileID) == [1, 2])
    }

    @Test("a folder knows how many bytes of duplicates lie inside")
    func inside() {
        let group = DuplicateGroup(files: [file("a/x/1.bin", id: 1, storage: 1), file("a/y/2.bin", id: 2, storage: 2), file("b/3.bin", id: 3, storage: 3)])
        let same = DuplicateGroup(files: [file("a/x/4.bin", id: 4, storage: 7), file("a/x/5.bin", id: 5, storage: 7)])
        #expect(DuplicateFinder.bytes(inside: ["a"], of: [group, same]) == 10 * MB)
        #expect(DuplicateFinder.bytes(inside: ["a", "x"], of: [group, same]) == 5 * MB)
        #expect(DuplicateFinder.bytes(inside: ["c"], of: [group, same]) == 0)
        #expect(DuplicateFinder.bytes(inside: [], of: [group, same]) == 15 * MB)
    }

    @Test("the hash cache knows a file by id, size and time, and forgets what is gone")
    func cache() {
        var cache = HashCache()
        let first = file("a", id: 1, time: 5)
        cache.set(.init(partial: "p", full: nil, storage: 3), for: first)
        #expect(cache.entry(for: first)?.partial == "p")
        #expect(cache.entry(for: file("moved/a", id: 1, time: 5)) != nil)
        #expect(cache.entry(for: file("a", id: 1, time: 6)) == nil)
        #expect(cache.entry(for: file("a", id: 1, size: 9, time: 5)) == nil)
        cache.keep(only: [file("b", id: 2)])
        #expect(cache.entries.isEmpty)
    }
}
