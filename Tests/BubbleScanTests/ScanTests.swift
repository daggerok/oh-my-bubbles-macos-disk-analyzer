import BubbleCore
import Foundation
import Testing
@testable import BubbleScan

private let MB = 1 << 20

private func scan(_ fixture: Fixture, threads: Int = 4, skip: Set<String> = []) -> FileTree {
    var options = ScanEngine.Options(root: fixture.path, rootName: "fixture")
    options.threads = threads
    options.skip = skip
    let engine = ScanEngine(options: options)
    let done = DispatchSemaphore(value: 0)
    engine.start { _ in done.signal() }
    done.wait()
    return engine.snapshot()
}

private func node(_ tree: FileTree, _ path: String) -> UInt32? {
    let components = path.split(separator: "/").map(String.init)
    let found = tree.resolve(components)
    return found.matched == components.count ? found.node : nil
}

@Suite struct ScanTests {
    @Test func sparseFileShowsItsRealSize() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let path = fixture.url("Docker.raw").path(percentEncoded: false)
        let descriptor = open(path, O_CREAT | O_RDWR, 0o644)
        #expect(descriptor >= 0)
        #expect(ftruncate(descriptor, 512 * 1024 * 1024) == 0)
        var data = [UInt8](repeating: 7, count: 2 * MB)
        #expect(pwrite(descriptor, &data, data.count, 100 * 1024 * 1024) == data.count)
        close(descriptor)

        let tree = scan(fixture)
        let file = try #require(node(tree, "Docker.raw"))
        #expect(tree.logical[Int(file)] == 512 * 1024 * 1024)
        #expect(tree.size[Int(file)] >= Int64(2 * MB))
        #expect(tree.size[Int(file)] < Int64(8 * MB))
        #expect(tree.flags(of: file).contains(.sparse))
        #expect(tree.size[0] == tree.size[Int(file)])
    }

    @Test func cloneIsCountedOnce() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let original = try fixture.write("original/app.bin", bytes: 3 * MB)
        for index in 0..<5 {
            try fixture.folder("copy\(index)")
            let target = fixture.url("copy\(index)/app.bin").path(percentEncoded: false)
            #expect(clonefile(original.path(percentEncoded: false), target, 0) == 0)
        }
        let tree = scan(fixture)
        #expect(tree.logical[0] == Int64(6 * 3 * MB))
        #expect(tree.size[0] == Int64(3 * MB))
        // the original has the lowest file id, so it holds the bytes
        #expect(tree.size[Int(try #require(node(tree, "original")))] == Int64(3 * MB))
        #expect(tree.size[Int(try #require(node(tree, "copy3")))] == 0)
        #expect(tree.flags(of: try #require(node(tree, "copy3/app.bin"))).contains(.clone))
    }

    @Test func hardLinkIsCountedOnce() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let original = try fixture.write("a/data.bin", bytes: 2 * MB)
        try fixture.folder("b")
        #expect(link(original.path(percentEncoded: false), fixture.url("b/same.bin").path(percentEncoded: false)) == 0)
        let tree = scan(fixture)
        #expect(tree.size[0] == Int64(2 * MB))
        #expect(tree.items[0] == 2)
        let first = tree.size[Int(try #require(node(tree, "a")))]
        let second = tree.size[Int(try #require(node(tree, "b")))]
        #expect([first, second].sorted() == [0, Int64(2 * MB)])
    }

    @Test func symbolicLinkLoopIsNotFollowed() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("real/file.bin", bytes: 2 * MB)
        #expect(symlink(fixture.path, fixture.url("real/loop").path(percentEncoded: false)) == 0)
        #expect(symlink("/", fixture.url("root").path(percentEncoded: false)) == 0)
        let tree = scan(fixture)
        #expect(tree.size[0] == Int64(2 * MB))
        #expect(tree.items[0] == 3)
    }

    @Test func closedFolderIsReportedAsUnreadable() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("open/file.bin", bytes: 2 * MB)
        try fixture.write("closed/secret.bin", bytes: 2 * MB)
        #expect(chmod(fixture.url("closed").path(percentEncoded: false), 0) == 0)
        let tree = scan(fixture)
        let closed = try #require(node(tree, "closed"))
        #expect(tree.flags(of: closed).contains(.unreadable))
        #expect(tree.unreadableCount == 1)
        #expect(tree.size[0] == Int64(2 * MB))
    }

    @Test func skippedFolderIsLockedAndNotRead() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("Documents/private.bin", bytes: 2 * MB)
        try fixture.write("other/file.bin", bytes: 2 * MB)
        let tree = scan(fixture, skip: [fixture.path + "/Documents"])
        let documents = try #require(node(tree, "Documents"))
        #expect(tree.flags(of: documents).contains(.locked))
        #expect(tree.children(of: documents).isEmpty)
        #expect(tree.size[0] == Int64(2 * MB))
    }

    @Test func manyFoldersOnManyThreadsAddUp() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        for a in 0..<12 {
            for b in 0..<12 { try fixture.write("d\(a)/e\(b)/small.txt", bytes: 4096) }
        }
        try fixture.write("d3/e4/big.bin", bytes: 2 * MB)
        let one = scan(fixture, threads: 1)
        let many = scan(fixture, threads: 8)
        #expect(one.size[0] == many.size[0])
        #expect(many.items[0] == 145)
        #expect(many.size[0] == Int64(144 * 4096 + 2 * MB))
        #expect(many.scannedAt != 0)
    }

    @Test func cacheFileRoundTrip() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/file.bin", bytes: 2 * MB)
        try fixture.folder("cache")
        let tree = scan(fixture)
        let cache = ScanCache(folder: fixture.url("cache"))
        try cache.save(tree)
        #expect(cache.load(volumeUUID: "", rootPath: fixture.path) == tree)
        #expect(cache.load(volumeUUID: "", rootPath: "/elsewhere") == nil)
        #expect(cache.load(volumeUUID: "other", rootPath: fixture.path) == nil)
        let attributes = try FileManager.default.attributesOfItem(atPath: cache.file(volumeUUID: "").path(percentEncoded: false))
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func bootVolumeAndItsContainer() throws {
        let boot = try VolumeInfo.boot()
        #expect(boot.total > 0)
        #expect(boot.available >= boot.freeNow)
        let volumes = VolumeInfo.containerVolumes()
        #expect(volumes.contains { $0.mountPoint == "/" })
        #expect(volumes.allSatisfy { $0.used >= 0 })
    }
}

@Suite("The numbers of a round of rescans")
struct ScanRoundTests {
    @Test("folders read one after another add up: the counters never fall back to zero")
    func sum() {
        var done = ScanEngine.Progress()
        done.entries = 1200
        done.directories = 200
        done.bytes = 5_000_000
        done.unreadable = 1
        var step = ScanEngine.Progress()
        // the next folder has just started
        #expect(ScanRound.sum(done, step).entries == 1200)
        #expect(ScanRound.sum(done, step).bytes == 5_000_000)
        step.entries = 30
        step.directories = 3
        step.bytes = 700
        step.sawSharedSpace = true
        let total = ScanRound.sum(done, step)
        #expect(total.entries == 1230)
        #expect(total.directories == 203)
        #expect(total.files == 1027)
        #expect(total.bytes == 5_000_700)
        #expect(total.unreadable == 1)
        #expect(total.sawSharedSpace)
    }

    @Test("the ring: bytes for a whole scan, folders done for a round, spinning while nothing is known")
    func fraction() {
        #expect(ScanRound.fraction(scanned: 0, expected: 0, scoped: false, stepsDone: 0, stepsLeft: 0) == nil)
        #expect(ScanRound.fraction(scanned: 0, expected: 100, scoped: false, stepsDone: 0, stepsLeft: 0) == nil)
        #expect(ScanRound.fraction(scanned: 50, expected: 100, scoped: false, stepsDone: 0, stepsLeft: 0) == 0.5)
        #expect(ScanRound.fraction(scanned: 500, expected: 100, scoped: false, stepsDone: 0, stepsLeft: 0) == 0.99)
        #expect(ScanRound.fraction(scanned: 5, expected: 0, scoped: true, stepsDone: 3, stepsLeft: 8) == 0.25)
        #expect(ScanRound.fraction(scanned: 20, expected: 80, scoped: true, stepsDone: 0, stepsLeft: 0) == 0.25)
        #expect(ScanRound.fraction(scanned: 20, expected: 0, scoped: true, stepsDone: 0, stepsLeft: 0) == nil)
    }
}

