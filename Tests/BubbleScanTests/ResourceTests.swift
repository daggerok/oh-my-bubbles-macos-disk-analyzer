import BubbleCore
import Foundation
import Testing
@testable import BubbleScan

/// The app as a good neighbour (R24, R25): what it reads of itself, and the jobs that used to run away
@Suite("Resources of the app itself", .serialized)
struct ResourceTests {
    @Test("the app can read its own memory, processor time and threads")
    func usage() {
        let first = ProcessUsage.now()
        #expect(first.footprint > 1 << 20)
        #expect(first.peakFootprint >= first.footprint / 2)
        #expect(first.threads >= 1)
        var spin = 0.0
        for index in 0..<3_000_000 { spin += Double(index).squareRoot() }
        #expect(spin > 0)
        #expect(ProcessUsage.now().cpuSeconds > first.cpuSeconds)
        var load = SystemLoad()
        let busy = load.sample()
        #expect(busy >= 0 && busy <= 1)
    }

    @Test("hashing a big file takes one buffer, not the file: 96 MB read, memory grows by less than 16 MB")
    func hashingKeepsNothing() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let file = try fixture.write("big.bin", bytes: 96 << 20).path(percentEncoded: false)
        let before = ProcessUsage.now().footprint
        let worker = Thread {
            // on a thread of its own, the way the search runs: nothing drains an autorelease pool for it
            #expect(FileHasher.full(path: file)?.count == 64)
            #expect(FileHasher.sameBytes(file, file))
        }
        let done = DispatchSemaphore(value: 0)
        let probe = Locked(Int64(0))
        let watcher = Thread {
            while !worker.isFinished {
                probe.withLock { $0 = max($0, ProcessUsage.now().footprint) }
                usleep(2000)
            }
            done.signal()
        }
        worker.start()
        watcher.start()
        done.wait()
        #expect(probe.withLock { $0 } - before < 16 << 20)
    }

    @Test("the hashes did not change with the new reader")
    func hashesAreTheSame() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let path = fixture.url("abc.txt")
        try Data("abc".utf8).write(to: path)
        // SHA-256 of "abc"
        #expect(FileHasher.full(path: path.path(percentEncoded: false)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(FileHasher.partial(path: path.path(percentEncoded: false), size: 3) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let other = fixture.url("abd.txt")
        try Data("abd".utf8).write(to: other)
        #expect(!FileHasher.sameBytes(path.path(percentEncoded: false), other.path(percentEncoded: false)))
        #expect(FileHasher.full(path: fixture.path + "/missing") == nil)
    }

    @Test("a scan held to one thread, then let go, reads the same as a free one; Stop ends it at once")
    func threadLimit() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        for a in 0..<10 {
            for b in 0..<10 { try fixture.write("d\(a)/e\(b)/small.txt", bytes: 1024) }
        }
        func run(_ change: (ScanEngine) -> Void) -> (tree: FileTree, complete: Bool) {
            var options = ScanEngine.Options(root: fixture.path, rootName: "fixture")
            options.threads = 4
            let engine = ScanEngine(options: options)
            let done = DispatchSemaphore(value: 0)
            let complete = Locked(false)
            change(engine)
            engine.start { finished in
                complete.withLock { $0 = finished }
                done.signal()
            }
            #expect(done.wait(timeout: .now() + 20) == .success)
            return (engine.snapshot(), complete.withLock { $0 })
        }
        let free = run { _ in }
        let held = run { $0.allow(threads: 1) }
        let changing = run { engine in
            engine.allow(threads: 1)
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.002) { engine.allow(threads: 4) }
        }
        #expect(free.complete && held.complete && changing.complete)
        #expect(held.tree.items[0] == 100)
        #expect(held.tree.size[0] == free.tree.size[0])
        #expect(changing.tree.size[0] == free.tree.size[0])
        let stopped = run { $0.cancel() }
        #expect(!stopped.complete)
    }
}
