import CoreServices
import Testing
@testable import BubbleScan

/// Events with the flags macOS sets, played through the same code the live stream uses
@Suite struct ChangeWatcherTests {
    private let merged = kFSEventStreamEventFlagMustScanSubDirs

    @Test func aMergedEventAsksForTheWholeFolder() {
        let batch = ChangeWatcher.batch(
            of: [("/data/big/", merged, 7), ("/data/notes/", kFSEventStreamEventFlagNone, 9)], root: "/data")
        #expect(batch.wholeFolders == ["/data/big"])
        #expect(batch.folders == ["/data/notes"])
        #expect(!batch.needsFullScan)
        #expect(batch.lastEvent == 9)
    }

    @Test func aMergedEventOfTheRootAsksForAFullScan() {
        for path in ["/data", "/"] {
            let batch = ChangeWatcher.batch(of: [(path, merged, 1)], root: "/data")
            #expect(batch.needsFullScan)
            #expect(batch.wholeFolders.isEmpty)
        }
    }

    @Test func droppedEventsAskForAFullScan() {
        let batch = ChangeWatcher.batch(of: [("/data/big", merged | kFSEventStreamEventFlagKernelDropped, 1)], root: "/data")
        #expect(batch.needsFullScan)
    }
}
