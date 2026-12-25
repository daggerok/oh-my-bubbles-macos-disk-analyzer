import BubbleCore
import Foundation
import Testing
@testable import BubbleScan

/// Everything here happens inside the fixture: the items, the made-up Trash folder and the log.
/// The remover is told to refuse anything outside the fixture, so a mistake in a test cannot reach real files
@Suite struct RemoverTests {
    private func remover(_ fixture: Fixture) -> Remover {
        var remover = Remover(
            policy: ProtectionPolicy(home: fixture.path + "/home"), log: RemovalLog(folder: fixture.path + "/log"),
            home: fixture.path + "/home")
        remover.trashRoot = fixture.path + "/trash"
        remover.allowedRoot = fixture.path
        return remover
    }

    private func exists(_ path: String) -> Bool {
        var status = stat()
        return lstat(path, &status) == 0
    }

    private func inode(_ path: String) -> UInt64 {
        var status = stat()
        return lstat(path, &status) == 0 ? UInt64(status.st_ino) : 0
    }

    @Test func trashKeepsTheFullOriginalPathAndNothingElse() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/sub/old.bin", bytes: 4096)
        try fixture.write("data/sub/keep.bin", bytes: 4096)
        let path = fixture.path + "/data/sub/old.bin"
        let remover = remover(fixture)
        let outcomes = remover.remove([RemovalItem(path: path, fileID: inode(path), size: 4096)], mode: .trash)
        #expect(outcomes.map(\.error) == [nil])
        let target = fixture.path + "/trash" + path
        #expect(outcomes[0].trash == target)
        #expect(!exists(path))
        #expect(exists(target))
        #expect(exists(fixture.path + "/data/sub/keep.bin"))
        // no metadata next to the item: its Trash folder holds exactly that one file
        #expect(try FileManager.default.contentsOfDirectory(atPath: ProtectionPolicy.parent(of: target)) == ["old.bin"])
        let records = remover.log.records()
        #expect(records.count == 1)
        #expect(records[0].original == path)
        #expect(records[0].trash == target)
        #expect(records[0].kind == .removed)
    }

    @Test func parentFoldersInTheTrashAreReused() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/a.bin", bytes: 100)
        try fixture.write("data/b.bin", bytes: 100)
        let remover = remover(fixture)
        let first = remover.remove([RemovalItem(path: fixture.path + "/data/a.bin")], mode: .trash)
        let second = remover.remove([RemovalItem(path: fixture.path + "/data/b.bin")], mode: .trash)
        #expect(first[0].error == nil && second[0].error == nil)
        let folder = fixture.path + "/trash" + fixture.path + "/data"
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder).sorted() == ["a.bin", "b.bin"])
        #expect(remover.log.records()[1].createdFolders.isEmpty)
    }

    @Test func anExistingTargetIsRefusedNotOverwritten() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/a.bin", bytes: 100)
        let path = fixture.path + "/data/a.bin"
        let remover = remover(fixture)
        #expect(remover.remove([RemovalItem(path: path)], mode: .trash)[0].error == nil)
        try fixture.write("data/a.bin", bytes: 200)
        let item = RemovalItem(path: path)
        let target = fixture.path + "/trash" + path
        #expect(remover.refusal(for: item, mode: .trash) == "Already in the Trash at \(target): empty the Trash or move it first")
        #expect(remover.remove([item], mode: .trash)[0].error != nil)
        #expect(exists(path))
        #expect(try FileManager.default.attributesOfItem(atPath: target)[.size] as? Int == 100)
        // the permanent way is still open
        #expect(remover.refusal(for: item, mode: .permanent) == nil)
    }

    @Test func undoPutsTheLastRemovalBackFromTheLog() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/one/a.bin", bytes: 100)
        try fixture.write("data/two/b.bin", bytes: 100)
        try fixture.write("data/c.bin", bytes: 100)
        let remover = remover(fixture)
        #expect(!remover.canUndo)
        _ = remover.remove([RemovalItem(path: fixture.path + "/data/c.bin")], mode: .trash)
        _ = remover.remove(
            [RemovalItem(path: fixture.path + "/data/one"), RemovalItem(path: fixture.path + "/data/two/b.bin")], mode: .trash)
        #expect(!exists(fixture.path + "/data/one"))
        #expect(remover.canUndo)
        let undone = remover.undoLast()
        #expect(undone.count == 2)
        #expect(undone.allSatisfy { $0.error == nil })
        #expect(exists(fixture.path + "/data/one/a.bin"))
        #expect(exists(fixture.path + "/data/two/b.bin"))
        // the folder this removal created in the Trash is gone, the one c.bin lies in stays
        #expect(!exists(fixture.path + "/trash" + fixture.path + "/data/two"))
        #expect(exists(fixture.path + "/trash" + fixture.path + "/data/c.bin"))
        // the next undo reaches the removal before it
        #expect(remover.canUndo)
        #expect(remover.undoLast().map(\.error) == [nil])
        #expect(exists(fixture.path + "/data/c.bin"))
        #expect(!remover.canUndo)
        #expect(!exists(fixture.path + "/trash" + fixture.path + "/data"))
    }

    @Test func undoRefusesWhenSomethingElseTookThePlace() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/a.bin", bytes: 100)
        let path = fixture.path + "/data/a.bin"
        let remover = remover(fixture)
        _ = remover.remove([RemovalItem(path: path)], mode: .trash)
        try fixture.write("data/a.bin", bytes: 7)
        let undone = remover.undoLast()
        #expect(undone[0].error == "Something else is at \(path) now")
        #expect(exists(fixture.path + "/trash" + path))
    }

    @Test func aFailedUndoStaysUndoable() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/a.bin", bytes: 100)
        try fixture.write("other/b.bin", bytes: 100)
        let path = fixture.path + "/data/a.bin"
        let remover = remover(fixture)
        _ = remover.remove([RemovalItem(path: path)], mode: .trash)
        // the place is taken: nothing comes back, and the log does not say it did
        try fixture.write("data/a.bin", bytes: 7)
        #expect(remover.undoLast().map { $0.error != nil } == [true])
        #expect(remover.log.records().map(\.kind) == [.removed])
        #expect(remover.log.removedItems().map(\.place) == [.inTrash])
        #expect(remover.canUndo)
        try FileManager.default.removeItem(atPath: path)
        // a window opened on another folder shares the log, but neither offers this removal nor spoils it
        var window = remover
        window.allowedRoot = fixture.path + "/other"
        #expect(!window.canUndo)
        #expect(window.undoLast().isEmpty)
        #expect(window.putBack(remover.log.lastUndoable()).map { $0.error != nil } == [true])
        // its own removal is found also under a newer one made elsewhere
        _ = window.remove([RemovalItem(path: fixture.path + "/other/b.bin")], mode: .trash)
        window.allowedRoot = fixture.path + "/data"
        #expect(window.undoLast().map(\.path) == [path])
        #expect(exists(path))
        #expect(remover.undoLast().map(\.path) == [fixture.path + "/other/b.bin"])
        #expect(!remover.canUndo)
    }

    @Test func anEmptiedTrashDoesNotHideTheRemovalBefore() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        for name in ["a.bin", "b.bin"] { try fixture.write("data/" + name, bytes: 100) }
        let remover = remover(fixture)
        for name in ["a.bin", "b.bin"] { _ = remover.remove([RemovalItem(path: fixture.path + "/data/" + name)], mode: .trash) }
        try FileManager.default.removeItem(atPath: fixture.path + "/trash" + fixture.path + "/data/b.bin")
        #expect(remover.undoLast().map(\.path) == [fixture.path + "/data/a.bin"])
        #expect(exists(fixture.path + "/data/a.bin"))
        #expect(!remover.canUndo)
    }

    @Test func aDryRunPutsNothingBack() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/sub/a.bin", bytes: 100)
        let path = fixture.path + "/data/sub/a.bin"
        var remover = remover(fixture)
        _ = remover.remove([RemovalItem(path: path)], mode: .trash)
        try FileManager.default.removeItem(atPath: fixture.path + "/data/sub")
        remover.dryRun = true
        #expect(!remover.canUndo)
        #expect(remover.putBack(remover.log.removedItems().map(\.record)).map(\.error) == [nil])
        #expect(!exists(fixture.path + "/data/sub"))
        #expect(exists(fixture.path + "/trash" + path))
        #expect(remover.log.records().map(\.kind) == [.removed])
    }

    @Test func aDeletionStoppedHalfwayIsToldAndLogged() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        for index in 0..<5 { try fixture.write("data/folder/\(index).bin", bytes: 8192) }
        try fixture.write("data/shut/only.bin", bytes: 8192)
        let folder = fixture.path + "/data/folder"
        // the last file in the order of the file system is locked, so the others go first
        let handle = try #require(opendir(folder))
        var names: [String] = []
        while let entry = readdir(handle) {
            let name = withUnsafeBytes(of: &entry.pointee.d_name) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            if name != ".", name != ".." { names.append(name) }
        }
        closedir(handle)
        let locked = [folder + "/" + (try #require(names.last)), fixture.path + "/data/shut/only.bin"]
        for path in locked { #expect(chflags(path, UInt32(UF_IMMUTABLE)) == 0) }
        defer { for path in locked { chflags(path, 0) } }

        let remover = remover(fixture)
        let outcomes = remover.remove(
            [RemovalItem(path: folder, size: 40960), RemovalItem(path: fixture.path + "/data/shut", size: 8192)], mode: .permanent)
        #expect(outcomes.map { $0.error != nil } == [true, true])
        // nothing went from the second folder: that is a plain failure
        #expect(outcomes.map(\.partial) == [true, false])
        let left = try FileManager.default.contentsOfDirectory(atPath: folder).count
        #expect(left < 5)
        #expect(outcomes[0].size == Int64(5 - left) * 8192)
        let list = remover.log.removedItems()
        #expect(list.map(\.place) == [.partlyDeleted])
        #expect(list.first?.record.size == outcomes[0].size)
        #expect(!remover.canUndo)
    }

    @Test func aFailedLogIsToldApartFromTheFiles() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/a.bin", bytes: 100)
        // a file where the log folder should be
        try fixture.write("log", bytes: 8)
        let path = fixture.path + "/data/a.bin"
        let remover = remover(fixture)
        let outcomes = remover.remove([RemovalItem(path: path), RemovalItem(path: fixture.path + "/data/none")], mode: .trash)
        #expect(!exists(path))
        #expect(outcomes[0].error == nil)
        #expect(outcomes[0].logError != nil)
        // the one that never moved has only its own error
        #expect(outcomes[1].error == "No longer there")
        #expect(outcomes[1].logError == nil)
    }

    @Test func permanentRemovalDeletesAndHasNoUndo() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/folder/a.bin", bytes: 100)
        let remover = remover(fixture)
        let outcomes = remover.remove([RemovalItem(path: fixture.path + "/data/folder")], mode: .permanent)
        #expect(outcomes[0].error == nil)
        #expect(outcomes[0].trash == nil)
        #expect(!exists(fixture.path + "/data/folder"))
        #expect(!exists(fixture.path + "/trash"))
        #expect(!remover.canUndo)
        #expect(remover.log.records().map(\.mode) == [.permanent])
    }

    @Test func blockedPathsAreRefused() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.folder("home/Library")
        try fixture.write("home/Documents/x.txt", bytes: 10)
        let remover = remover(fixture)
        for path in ["/home", "/home/Library", "/home/Documents"] {
            let item = RemovalItem(path: fixture.path + path, flags: .directory)
            #expect(remover.refusal(for: item, mode: .trash) != nil, "\(path)")
            #expect(remover.remove([item], mode: .permanent)[0].error != nil)
            #expect(exists(fixture.path + path))
        }
        let restricted = RemovalItem(path: fixture.path + "/home/Documents/x.txt", flags: .restricted)
        #expect(remover.remove([restricted], mode: .trash)[0].error == ProtectedKind.restricted.plain)
        #expect(remover.log.records().isEmpty)
    }

    @Test("the flags on disk are asked again, whatever the scan said", arguments: [
        (UInt32(SF_DATALESS), ProtectedKind.dataless), (UInt32(SF_RESTRICTED), .restricted),
    ])
    func flagsOnDiskAreRefused(flag: UInt32, kind: ProtectedKind) throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/a.bin", bytes: 100)
        let path = fixture.path + "/data/a.bin"
        var remover = remover(fixture)
        remover.fileFlags = { _ in flag }
        for mode in [RemovalMode.trash, .permanent] {
            #expect(remover.remove([RemovalItem(path: path)], mode: mode)[0].error == kind.plain)
            #expect(exists(path))
        }
        #expect(remover.log.records().isEmpty)
        remover.fileFlags = { $0.st_flags }
        #expect(remover.refusal(for: RemovalItem(path: path), mode: .trash) == nil)
    }

    @Test func aChangedFileIdIsRefused() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/a.bin", bytes: 100)
        let path = fixture.path + "/data/a.bin"
        let scanned = inode(path)
        try FileManager.default.removeItem(atPath: path)
        try fixture.write("data/other.bin", bytes: 100)
        try fixture.write("data/a.bin", bytes: 100)
        #expect(inode(path) != scanned)
        let remover = remover(fixture)
        #expect(remover.remove([RemovalItem(path: path, fileID: scanned)], mode: .trash)[0].error == "Changed since the scan: scan again first")
        #expect(remover.remove([RemovalItem(path: fixture.path + "/data/gone", fileID: 5)], mode: .trash)[0].error == "No longer there")
        #expect(exists(path))
    }

    @Test("a link is judged by the disk it lies on, not by what it points to")
    func aLinkIsNotFollowed() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let files = FileManager.default
        try files.createSymbolicLink(atPath: fixture.path + "/system", withDestinationPath: "/usr/bin/true")
        try files.createSymbolicLink(atPath: fixture.path + "/broken", withDestinationPath: fixture.path + "/nothing")
        var remover = Remover(
            policy: ProtectionPolicy(home: fixture.path, appPath: "/nowhere"),
            log: RemovalLog(folder: fixture.path + "/log"), home: fixture.path)
        remover.allowedRoot = fixture.path
        for name in ["/system", "/broken"] {
            let item = RemovalItem(path: fixture.path + name)
            // only asked, nothing is moved: the Trash here is the real one of the volume
            #expect(remover.refusal(for: item, mode: .trash) == nil, "\(name)")
            #expect(remover.refusal(for: item, mode: .permanent) == nil, "\(name)")
            #expect(remover.trashTarget(for: item.path) != nil, "\(name)")
        }
    }

    @Test func nothingOutsideTheAllowedFolderIsTouched() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let outside = try Fixture()
        defer { outside.remove() }
        try outside.write("victim.bin", bytes: 100)
        let remover = remover(fixture)
        let item = RemovalItem(path: outside.path + "/victim.bin")
        #expect(remover.remove([item], mode: .trash)[0].error?.hasPrefix("Outside") == true)
        #expect(remover.remove([item], mode: .permanent)[0].error?.hasPrefix("Outside") == true)
        #expect(remover.remove([RemovalItem(path: fixture.path + "/../" + outside.root.lastPathComponent + "/victim.bin")], mode: .permanent)[0].error != nil)
        #expect(exists(outside.path + "/victim.bin"))
    }

    @Test func dryRunLogsAndTouchesNothing() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("data/a.bin", bytes: 100)
        let path = fixture.path + "/data/a.bin"
        var remover = remover(fixture)
        remover.dryRun = true
        for mode in [RemovalMode.trash, .permanent] {
            let outcomes = remover.remove([RemovalItem(path: path, size: 100)], mode: mode)
            #expect(outcomes[0].error == nil)
        }
        #expect(exists(path))
        #expect(!exists(fixture.path + "/trash"))
        #expect(remover.log.records().map(\.kind) == [.dryRun, .dryRun])
        #expect(!remover.canUndo)
    }

    @Test func aFolderThatCannotBeWrittenNeedsAdministratorRights() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.write("closed/a.bin", bytes: 100)
        chmod(fixture.path + "/closed", 0o500)
        let remover = remover(fixture)
        #expect(remover.remove([RemovalItem(path: fixture.path + "/closed/a.bin")], mode: .trash)[0].error == "Needs administrator rights")
        chmod(fixture.path + "/closed", 0o700)
        #expect(exists(fixture.path + "/closed/a.bin"))
    }

    @Test func aDuplicateIsRemovedOnlyWhileItAndTheKeptCopyAreWhatTheSearchSaw() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let remover = remover(fixture)
        let copy = fixture.path + "/data/copy.bin"
        let kept = fixture.path + "/data/kept.bin"
        func stamp(_ path: String) -> FileStamp {
            var info = stat()
            lstat(path, &info)
            return FileStamp(path: path, size: Int64(info.st_size), mtime: UInt32(info.st_mtimespec.tv_sec))
        }
        func edit(_ path: String, seconds: Int) throws {
            // an edit in place that keeps the size and the file id, some time later
            let id = inode(path)
            let handle = try FileHandle(forWritingTo: URL(filePath: path))
            try handle.write(contentsOf: Data([1, 2, 3]))
            try handle.close()
            var times = [timeval(tv_sec: seconds, tv_usec: 0), timeval(tv_sec: seconds, tv_usec: 0)]
            #expect(utimes(path, &times) == 0)
            #expect(inode(path) == id)
        }
        for mode in [RemovalMode.trash, .permanent] {
            // the copy itself, the copy that stays, and the copy that stays being gone
            let spoils: [(changed: String, spoil: () throws -> Void)] = [
                (copy, { try edit(copy, seconds: 2_000_000_000) }),
                (kept, { try edit(kept, seconds: 2_000_000_000) }),
                (kept, { try FileManager.default.removeItem(atPath: kept) }),
            ]
            for (changed, spoil) in spoils {
                try fixture.write("data/copy.bin", bytes: 4096)
                try fixture.write("data/kept.bin", bytes: 4096)
                let item = RemovalItem(path: copy, fileID: inode(copy), size: 4096, unchanged: [stamp(copy), stamp(kept)])
                #expect(remover.refusal(for: item, mode: mode) == nil)
                try spoil()
                #expect(remover.remove([item], mode: mode)[0].error == "Changed since the duplicate search: \(changed)")
                #expect(exists(copy))
            }
            // nothing changed: it goes, the other one stays
            try fixture.write("data/copy.bin", bytes: 4096)
            try fixture.write("data/kept.bin", bytes: 4096)
            let item = RemovalItem(path: copy, fileID: inode(copy), size: 4096, unchanged: [stamp(copy), stamp(kept)])
            #expect(remover.remove([item], mode: mode)[0].error == nil)
            #expect(!exists(copy))
            #expect(exists(kept))
        }
    }
}

@Suite struct FreedSpaceMeterTests {
    @Test func clonesAndHardLinksFreeOnlyWhenAllCopiesGo() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let mb = 1 << 20
        let original = try fixture.write("keep/original.bin", bytes: 4 * mb).path(percentEncoded: false)
        try fixture.folder("copies")
        try fixture.folder("links")
        for index in 0..<3 { #expect(clonefile(original, fixture.path + "/copies/clone\(index).bin", 0) == 0) }
        let linked = try fixture.write("links/a.bin", bytes: 2 * mb).path(percentEncoded: false)
        #expect(link(linked, fixture.path + "/keep/b.bin") == 0)
        try fixture.write("copies/plain.bin", bytes: 3 * mb)

        // the clones without the original, one of two names: only the plain file comes back
        let some = try #require(FreedSpaceMeter.measure([fixture.path + "/copies", linked]))
        #expect(some.files == 5)
        #expect(some.freed >= Int64(3 * mb) && some.freed < Int64(4 * mb))
        #expect(some.kept >= Int64(6 * mb))
        // everything: all of it comes back, each shared stream once
        let all = try #require(FreedSpaceMeter.measure([fixture.path + "/copies", fixture.path + "/links", fixture.path + "/keep"]))
        #expect(all.files == 7)
        #expect(all.freed >= Int64(9 * mb) && all.freed < Int64(10 * mb))
        #expect(all.kept == 0)
        #expect(FreedSpaceMeter.measure([fixture.path + "/copies"], cancelled: { true }) == nil)
    }

    @Test func theOldFoldersMoveToTheNewBundleID() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        // a clean move
        try fixture.write("Caches/old/scan.bin", bytes: 10)
        IdentityMigrator.apply(.move(from: fixture.path + "/Caches/old", to: fixture.path + "/Caches/new"))
        #expect(FileManager.default.fileExists(atPath: fixture.path + "/Caches/new/scan.bin"))
        #expect(!FileManager.default.fileExists(atPath: fixture.path + "/Caches/old"))
        // a move that was cut short: the new file wins, what the new folder lacks moves over, the old folder goes
        try fixture.write("Support/old/removals.jsonl", bytes: 10)
        try fixture.write("Support/old/extra.txt", bytes: 5)
        try fixture.write("Support/new/removals.jsonl", bytes: 20)
        IdentityMigrator.apply(.merge(from: fixture.path + "/Support/old", to: fixture.path + "/Support/new"))
        let kept = try FileManager.default.attributesOfItem(atPath: fixture.path + "/Support/new/removals.jsonl")[.size] as? Int
        #expect(kept == 20)
        #expect(FileManager.default.fileExists(atPath: fixture.path + "/Support/new/extra.txt"))
        #expect(!FileManager.default.fileExists(atPath: fixture.path + "/Support/old"))
        // a second run changes nothing
        IdentityMigrator.apply(.move(from: fixture.path + "/Caches/old", to: fixture.path + "/Caches/new"))
        #expect(FileManager.default.fileExists(atPath: fixture.path + "/Caches/new/scan.bin"))
    }

    /// A made-up folder: two real copies, a hard link and a clone of the first, a file of the same size with other
    /// bytes, and one that differs only in the middle
    private func twins(_ fixture: Fixture) throws -> [DuplicateFile] {
        let size = 3 << 20
        let first = try fixture.write("a/photo.bin", bytes: size)
        let data = try Data(contentsOf: first)
        try fixture.folder("b")
        try data.write(to: fixture.url("b/copy.bin"))
        #expect(link(fixture.path + "/a/photo.bin", fixture.path + "/b/link.bin") == 0)
        #expect(clonefile(fixture.path + "/a/photo.bin", fixture.path + "/b/clone.bin", 0) == 0)
        try fixture.write("b/other.bin", bytes: size)
        var middle = data
        middle[size / 2] = middle[size / 2] &+ 1
        try middle.write(to: fixture.url("b/middle.bin"))
        return try ["a/photo.bin", "b/copy.bin", "b/link.bin", "b/clone.bin", "b/other.bin", "b/middle.bin"].map { path in
            var info = stat()
            #expect(stat(fixture.path + "/" + path, &info) == 0)
            return DuplicateFile(path: path.split(separator: "/").map(String.init), fileID: UInt64(info.st_ino), logical: Int64(info.st_size), mtime: UInt32(info.st_mtimespec.tv_sec))
        }
    }

    @Test func duplicatesAreFoundByContentAndSharedStorageIsNotCounted() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let files = try twins(fixture)
        let result = try #require(DuplicateScanner.run(root: fixture.path, candidates: [files], cache: HashCache(), cancelled: Locked(false)) { _ in })
        #expect(result.groups.count == 1)
        let group = result.groups[0]
        #expect(Set(group.files.map(\.name)) == ["photo.bin", "copy.bin", "link.bin", "clone.bin"])
        // the hard link and the clone share the space of the first file: only the real copy frees anything
        #expect(group.storages == 2)
        #expect(group.reclaimable == 3 << 20)
        // the second pass reads nothing: every hash is in the cache
        #expect(result.cache.entries.count == 5)
        let again = try #require(DuplicateScanner.run(root: fixture.path, candidates: [files], cache: result.cache, cancelled: Locked(false)) { _ in })
        #expect(again.groups == result.groups)
        // stopped: no answer, nothing half-done is shown
        #expect(DuplicateScanner.run(root: fixture.path, candidates: [files], cache: HashCache(), cancelled: Locked(true)) { _ in } == nil)
        // what a search has read is handed over as it goes, so a stopped search is not lost work
        let learned = Locked(HashCache())
        _ = DuplicateScanner.run(root: fixture.path, candidates: [files], cache: HashCache(), cancelled: Locked(false), learned: learned) { _ in }
        #expect(learned.withLock { $0 } == result.cache)
    }

    @Test func aCopyBecomesACloneOnlyWhenTheBytesAreTheSame() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try twins(fixture)
        let keeper = fixture.path + "/a/photo.bin"
        let copy = fixture.path + "/b/copy.bin"
        let before = try Data(contentsOf: URL(filePath: copy))
        #expect(FileHasher.storage(path: copy, size: 3 << 20) != FileHasher.storage(path: keeper, size: 3 << 20))
        try CloneMerger.replace(copy: copy, withCloneOf: keeper)
        #expect(try Data(contentsOf: URL(filePath: copy)) == before)
        #expect(FileHasher.storage(path: copy, size: 3 << 20) == FileHasher.storage(path: keeper, size: 3 << 20))
        // other bytes: refused, the file is untouched, nothing is left next to it
        let other = try Data(contentsOf: fixture.url("b/middle.bin"))
        #expect(throws: CloneMerger.Failure.differs) { try CloneMerger.replace(copy: fixture.path + "/b/middle.bin", withCloneOf: keeper) }
        #expect(try Data(contentsOf: fixture.url("b/middle.bin")) == other)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.path + "/b").count == 5)
    }

    @Test func mergedClonesAreNotOfferedAgainFromTheCache() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        func scanned(_ path: String) throws -> DuplicateFile {
            var info = stat()
            try #require(lstat(fixture.path + "/" + path, &info) == 0)
            return DuplicateFile(
                path: path.split(separator: "/").map(String.init), fileID: UInt64(info.st_ino), logical: Int64(info.st_size),
                mtime: UInt32(info.st_mtimespec.tv_sec))
        }
        func search(_ cache: HashCache) throws -> (groups: [DuplicateGroup], cache: HashCache) {
            let files = try ["a/photo.bin", "b/copy.bin"].map(scanned)
            return try #require(DuplicateScanner.run(root: fixture.path, candidates: [files], cache: cache, cancelled: Locked(false)) { _ in })
        }
        let first = try fixture.write("a/photo.bin", bytes: 2 << 20)
        try fixture.folder("b")
        try Data(contentsOf: first).write(to: fixture.url("b/copy.bin"))
        let before = try search(HashCache())
        #expect(before.groups.map(\.reclaimable) == [2 << 20])
        try CloneMerger.replace(copy: fixture.path + "/b/copy.bin", withCloneOf: fixture.path + "/a/photo.bin")
        let after = try search(before.cache)
        #expect(after.groups.map(\.reclaimable) == [0])
        #expect(after.groups.map(\.alreadyShared) == [true])
        // the cache learned the new number too
        let kept = try scanned("a/photo.bin")
        #expect(after.cache.entry(for: kept)?.storage == FileHasher.storage(path: fixture.path + "/a/photo.bin", size: kept.logical))
        // a copy that is gone by the end of the search leaves no group of one
        let files = try ["a/photo.bin", "b/copy.bin"].map(scanned)
        try FileManager.default.removeItem(atPath: fixture.path + "/b/copy.bin")
        let gone = try #require(DuplicateScanner.run(root: fixture.path, candidates: [files], cache: after.cache, cancelled: Locked(false)) { _ in })
        #expect(gone.groups.isEmpty)
    }
}
