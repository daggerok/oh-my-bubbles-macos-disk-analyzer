import BubbleCore
import Foundation
import Testing
@testable import BubbleScan

/// Real volumes of other file systems: disk images made inside the fixture, mounted under a random name in /Volumes
/// (macOS refuses to mount FAT and ExFAT inside Documents), detached at the end
@Suite(.serialized) struct ExternalVolumeTests {
    static let fileSystems = ["APFS", "ExFAT", "MS-DOS FAT32"]

    private func hdiutil(_ arguments: [String]) throws {
        let task = Process()
        task.executableURL = URL(filePath: "/usr/bin/hdiutil")
        task.arguments = arguments + ["-quiet"]
        try task.run()
        task.waitUntilExit()
        try #require(task.terminationStatus == 0, "hdiutil \(arguments.joined(separator: " "))")
    }

    /// Runs `body` with the path of a fresh, empty volume
    private func withVolume(_ fileSystem: String, _ body: (Fixture, String) throws -> Void) throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        // FAT allows 11 capital letters and digits
        let name = "OMB" + UUID().uuidString.prefix(8)
        let (image, mount) = (fixture.path + "/volume.dmg", "/Volumes/" + name)
        try #require(!RemovalLog.exists(mount))
        try hdiutil(["create", "-size", "100m", "-fs", fileSystem, "-volname", name, image])
        try hdiutil(["attach", image, "-nobrowse"])
        // before the fixture goes: nothing is deleted through a mounted volume
        defer { try? hdiutil(["detach", mount, "-force"]) }
        try #require(RemovalLog.exists(mount))
        try body(fixture, mount)
    }

    @Test(arguments: fileSystems) func theFirstRemovalOnAVolumeMakesItsTrash(fileSystem: String) throws {
        try withVolume(fileSystem) { fixture, mount in
            let volume = Fixture(volume: mount)
            try volume.write("films/a.mkv", bytes: 3 << 20)
            try volume.write("films/b.mkv", bytes: 1 << 20)
            var remover = Remover(
                policy: ProtectionPolicy(home: fixture.path + "/home"), log: RemovalLog(folder: fixture.path + "/log"),
                home: fixture.path + "/home")
            remover.allowedRoot = mount
            let trash = mount + "/.Trashes/\(getuid())"
            // the Trash of the volume and no other
            try #require(remover.trashTarget(for: mount + "/films/a.mkv") == trash + "/films/a.mkv")
            try #require(!RemovalLog.exists(mount + "/.Trashes"))

            let outcomes = remover.remove(["a", "b"].map { RemovalItem(path: mount + "/films/\($0).mkv") }, mode: .trash)
            #expect(outcomes.map(\.error) == [nil, nil])
            #expect(RemovalLog.exists(trash + "/films/a.mkv"))
            #expect(!RemovalLog.exists(mount + "/films/a.mkv"))
            if fileSystem == "APFS" {
                var status = stat()
                #expect(lstat(mount + "/.Trashes", &status) == 0 && status.st_mode & 0o7777 == 0o1311)
                #expect(lstat(trash, &status) == 0 && status.st_mode & 0o7777 == 0o700)
            }

            #expect(remover.undoLast().map(\.error) == [nil, nil])
            #expect(RemovalLog.exists(mount + "/films/a.mkv"))
            #expect(!RemovalLog.exists(trash + "/films"))
        }
    }

    @Test(arguments: fileSystems) func filesOfAVolumeHaveTheirSize(fileSystem: String) throws {
        try withVolume(fileSystem) { fixture, mount in
            let volume = Fixture(volume: mount)
            try volume.write("films/a.mkv", bytes: 3 << 20)
            try volume.write("films/b.txt", bytes: 700)
            FileManager.default.createFile(atPath: mount + "/films/empty", contents: nil)
            sync()
            var batch = DirectoryBatch()
            #expect(BulkDirectoryReader().read(path: mount + "/films", into: &batch) == 0)
            #expect(batch.entries.count >= 3)
            for entry in batch.entries {
                var status = stat()
                #expect(lstat(mount + "/films/" + batch.name(of: entry), &status) == 0)
                #expect(entry.allocated == Int64(status.st_blocks) * 512, "\(batch.name(of: entry))")
                if batch.name(of: entry) == "a.mkv" { #expect(entry.allocated == 3 << 20) }
            }
        }
    }
}
