import BubbleCore
import Foundation
import Testing
@testable import BubbleScan

/// The Removed items list and the two Trash actions (owner request R28). Everything happens inside the fixture:
/// the items, the made-up Trash folder and the log. The real Trash is never a target here
@Suite struct RemovedItemsTests {
    private func remover(_ fixture: Fixture) -> Remover {
        var remover = Remover(
            policy: ProtectionPolicy(home: fixture.path + "/home"), log: RemovalLog(folder: fixture.path + "/log"),
            home: fixture.path + "/home")
        remover.trashRoot = fixture.path + "/trash"
        remover.allowedRoot = fixture.path
        return remover
    }

    private func exists(_ path: String) -> Bool { RemovalLog.exists(path) }

    private func item(_ path: String) -> RemovalItem {
        var status = stat()
        lstat(path, &status)
        return RemovalItem(path: path, fileID: UInt64(status.st_ino), size: 4096)
    }

    @Test func theListSaysWhereEveryRemovedThingIsNow() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        for name in ["a.bin", "b.bin", "c.bin", "d.bin", "e.bin"] { try fixture.write("data/" + name, bytes: 4096) }
        let remover = remover(fixture)
        let path = { (name: String) in fixture.path + "/data/" + name }
        #expect(remover.remove([item(path("a.bin")), item(path("b.bin")), item(path("c.bin"))], mode: .trash).allSatisfy { $0.error == nil })
        #expect(remover.remove([item(path("d.bin"))], mode: .permanent).allSatisfy { $0.error == nil })
        #expect(remover.remove([item(path("e.bin"))], mode: .trash).allSatisfy { $0.error == nil })

        var list = remover.log.removedItems()
        #expect(list.map(\.name) == ["e.bin", "d.bin", "c.bin", "b.bin", "a.bin"])
        #expect(list.map(\.place) == [.inTrash, .deleted, .inTrash, .inTrash, .inTrash])

        // one item of a batch of three is put back from the list: only that one moves
        let b = try #require(list.first { $0.name == "b.bin" })
        #expect(remover.putBack([b.record]).map(\.error) == [nil])
        #expect(exists(path("b.bin")))
        #expect(!exists(path("a.bin")))
        // somebody empties a part of the Trash by hand
        try FileManager.default.removeItem(atPath: fixture.path + "/trash" + path("c.bin"))
        // and one is deleted from the Trash for good by the app
        let a = try #require(list.first { $0.name == "a.bin" })
        #expect(remover.purge([a.record]).map(\.error) == [nil])
        #expect(!exists(fixture.path + "/trash" + path("a.bin")))

        // only the item that came back counts as taken back, not the others removed with it
        #expect(remover.log.removals().filter(\.undone).map(\.path) == [path("b.bin")])

        list = remover.log.removedItems()
        #expect(list.map(\.name) == ["e.bin", "d.bin", "c.bin", "b.bin", "a.bin"])
        #expect(list.map(\.place) == [.inTrash, .deleted, .gone, .putBack, .deleted])
        // Cmd-Z still finds the newest thing that is in the Trash
        #expect(remover.log.lastUndoable().map(\.original) == [path("e.bin")])
    }

    @Test func purgeDeletesOnlyWhatTheAppPutIntoTheTrash() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/sub/mine.bin", bytes: 4096)
        try fixture.write("data/keep.bin", bytes: 4096)
        // something another app left in the same Trash
        try fixture.write("trash/foreign.bin", bytes: 4096)
        let remover = remover(fixture)
        let path = fixture.path + "/data/sub/mine.bin"
        #expect(remover.remove([item(path)], mode: .trash).map(\.error) == [nil])
        let records = remover.log.removedItems().filter { $0.place == .inTrash }.map(\.record)
        #expect(remover.purge(records).map(\.error) == [nil])
        #expect(!exists(fixture.path + "/trash" + path))
        // the folders the removal made in the Trash went with it, the rest stays
        #expect(!exists(fixture.path + "/trash" + fixture.path + "/data"))
        #expect(exists(fixture.path + "/trash/foreign.bin"))
        #expect(exists(fixture.path + "/data/keep.bin"))
        // a second time there is nothing to delete, and it says so
        #expect(remover.purge(records).map { $0.error != nil } == [true])
    }

    @Test func purgeRefusesAPathOutsideTheTrash() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/precious.bin", bytes: 4096)
        let remover = remover(fixture)
        let precious = fixture.path + "/data/precious.bin"
        // a log line that was tampered with: its "trash" points at a real file, also through ".."
        for bad in [precious, fixture.path + "/trash/../data/precious.bin", fixture.path + "/trash"] {
            let record = RemovalRecord(date: Date(), batch: "x", kind: .removed, mode: .trash, original: precious, trash: bad, size: 1)
            #expect(remover.purge([record]).map { $0.error != nil } == [true])
        }
        #expect(exists(precious))
    }

    @Test func emptyTrashTakesEverythingInTheMadeUpTrashAndNothingElse() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/old.bin", bytes: 8192)
        try fixture.write("data/keep.bin", bytes: 4096)
        try fixture.write("trash/foreign/deep/file.bin", bytes: 8192)
        let remover = remover(fixture)
        #expect(remover.remove([item(fixture.path + "/data/old.bin")], mode: .trash).map(\.error) == [nil])
        #expect(remover.trashRoots() == [fixture.path + "/trash"])
        #expect(remover.trashSize() >= 16384)
        #expect(remover.emptyTrash().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.path + "/trash").isEmpty)
        #expect(remover.trashSize() == 0)
        #expect(exists(fixture.path + "/data/keep.bin"))
        #expect(remover.log.removedItems().map(\.place) == [.gone])
    }

    @Test func aDryRunDeletesNothing() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/old.bin", bytes: 4096)
        var remover = remover(fixture)
        let path = fixture.path + "/data/old.bin"
        #expect(remover.remove([item(path)], mode: .trash).map(\.error) == [nil])
        remover.dryRun = true
        let records = remover.log.removedItems().map(\.record)
        #expect(remover.purge(records).map(\.error) == [nil])
        #expect(remover.emptyTrash().isEmpty)
        #expect(exists(fixture.path + "/trash" + path))
        #expect(remover.log.removedItems().map(\.place) == [.inTrash])
    }
}
