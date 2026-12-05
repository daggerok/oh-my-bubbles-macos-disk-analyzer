import Testing
@testable import BubbleCore

@Suite struct ScanProgressTests {
    @Test func percentIsScannedBytesOfUsedBytes() {
        #expect(ScanProgress(scanned: 62, expected: 100, finished: false).percent == 62)
        #expect(ScanProgress(scanned: 0, expected: 100, finished: false).percent == 0)
        #expect(ScanProgress(scanned: 245_000_000_000, expected: 393_000_000_000, finished: false).percent == 62)
    }

    @Test func aRunningScanStopsAt99() {
        #expect(ScanProgress(scanned: 100, expected: 100, finished: false).percent == 99)
        // clones counted elsewhere or a volume that grew can push the count past the expectation
        #expect(ScanProgress(scanned: 180, expected: 100, finished: false).percent == 99)
        #expect(ScanProgress(scanned: 40, expected: 100, finished: true).percent == 100)
        #expect(ScanProgress(scanned: -5, expected: 100, finished: false).percent == 0)
    }

    @Test func unknownTotalHasNoPercent() {
        let progress = ScanProgress(scanned: 500, expected: 0, finished: false)
        #expect(progress.percent == nil)
        #expect(progress.text == "")
        #expect(ScanProgress(scanned: 500, expected: 0, finished: true).percent == 100)
    }

    @Test func aboutWhenItCannotBeExact() {
        #expect(ScanProgress(scanned: 62, expected: 100, finished: false).text == "62%")
        #expect(ScanProgress(scanned: 62, expected: 100, finished: false, sharedSpace: true).text == "about 62%")
        #expect(ScanProgress(scanned: 62, expected: 100, finished: false, unreadable: 3).text == "about 62%")
        #expect(ScanProgress(scanned: 62, expected: 100, finished: false, limited: true).isApproximate)
        #expect(ScanProgress(scanned: 62, expected: 100, finished: true, sharedSpace: true).text == "100%")
    }

    @Test func elapsedTime() {
        #expect(ScanProgress.elapsed(0.4) == "0 s")
        #expect(ScanProgress.elapsed(14.9) == "14 s")
        #expect(ScanProgress.elapsed(125) == "2 min 05 s")
        #expect(ScanProgress.elapsed(-3) == "0 s")
    }

    @Test func updatesAreRateLimited() {
        var limiter = RateLimiter(interval: 0.1)
        // a timer that fires every 30 ms for one second gets through at 0, 0.12, 0.24 ... 0.96: 9 times, not 34
        var allowed = 0
        for tick in 0..<34 where limiter.allows(at: Double(tick) * 0.03 + 100) { allowed += 1 }
        #expect(allowed == 9)
        let tooSoon = limiter.allows(at: 100.99)
        #expect(!tooSoon)
        limiter.reset()
        let afterReset = limiter.allows(at: 100.99)
        #expect(afterReset)
    }

    @Test func pendingFoldersAreCountedUpToTheRoot() {
        var builder = TreeBuilder(tree: FileTree(rootPath: "/r", rootName: "r"))
        #expect(builder.tree.isScanning(0))
        var batch = DirectoryBatch()
        for (index, name) in ["a", "b"].enumerated() {
            var entry = RawEntry()
            entry.kind = .directory
            entry.fileID = UInt64(index + 10)
            batch.append(entry, name: name)
        }
        let children = builder.commit(directory: 0, batch: batch)
        #expect(builder.tree.pending[0] == 2)
        #expect(builder.tree.level(of: 0).allSatisfy { $0.flags.contains(.scanning) })
        _ = builder.commit(directory: children[0].node, batch: DirectoryBatch())
        #expect(!builder.tree.isScanning(children[0].node))
        #expect(builder.tree.isScanning(children[1].node))
        #expect(builder.tree.isScanning(0))
        builder.skip(directory: children[1].node, flag: .locked)
        #expect(!builder.tree.isScanning(0))
        #expect(!builder.tree.level(of: 0).contains { $0.flags.contains(.scanning) })
        builder.finish(at: 5)
        #expect(builder.tree.pending.isEmpty)
    }

    @Test func pathsForTheStatusLine() {
        #expect(PathDisplay.tilde("/Users/me/Library/Caches", home: "/Users/me") == "~/Library/Caches")
        #expect(PathDisplay.tilde("/Users/me", home: "/Users/me") == "~")
        #expect(PathDisplay.tilde("/Users/meow/x", home: "/Users/me") == "/Users/meow/x")
        #expect(PathDisplay.middle("/short", limit: 20) == "/short")
        let cut = PathDisplay.middle("/Users/me/Library/Application Support/Something/Very/Deep/file", limit: 30)
        #expect(cut.count == 30)
        #expect(cut.hasPrefix("/Users/me/Lib"))
        #expect(cut.hasSuffix("Deep/file"))
        #expect(cut.contains("..."))
    }
}
