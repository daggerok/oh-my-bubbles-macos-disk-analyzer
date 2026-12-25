import Testing
@testable import BubbleCore

private let MB: Int64 = 1 << 20

@Suite struct ProtectionPolicyTests {
    let policy = ProtectionPolicy(home: "/Users/me", appPath: "/Users/me/Applications/Oh my Bubbles.app")

    @Test(arguments: [
        "/", "/System", "/System/Library/Fonts", "/bin/ls", "/sbin", "/usr", "/usr/bin/swift", "/usr/local",
        "/private", "/private/var", "/private/var/vm/swapfile0", "/System/Volumes/Preboot/x", "/System/Volumes/Data",
        "/Applications", "/Library", "/Users", "/Users/me", "/Users/me/Library", "/Users/me/Desktop",
        "/Users/me/Documents", "/Users/me/Downloads", "/.Spotlight-V100", "/.fseventsd",
        "/Users/me/.Trash/old", "/Users/me/Applications/Oh my Bubbles.app",
        "/Users/me/Applications/Oh my Bubbles.app/Contents/MacOS/OhMyBubbles", "/Users/me/Applications",
        "/System/Volumes/Data/Users/me/Library", "/System/Volumes/Data/Applications", "relative/path",
        "/Users/me/Downloads/../Library", "/Users/me/./Downloads",
    ])
    func blocked(path: String) {
        #expect(policy.verdict(path: path).isBlocked, "\(path)")
    }

    @Test("what apps cannot live without is never removed, with a plain reason", arguments: [
        ("/Users/me/Library/Mail", ProtectedKind.mail), ("/Users/me/Library/Mail/V10/INBOX.mbox", .mail),
        ("/Users/me/Library/Messages/chat.db", .messages), ("/Users/me/Library/Keychains/login.keychain-db", .keychains),
        ("/Users/me/Library/Calendars", .calendarsContacts), ("/Users/me/Library/Application Support/AddressBook/x", .calendarsContacts),
        ("/Users/me/Library/Safari/History.db", .safari), ("/Users/me/Library/Photos", .photosData), ("/Users/me/.ssh/id_ed25519", .sshKeys),
        ("/Users/me/Library/Preferences", .preferences), ("/Users/me/Library/Application Support", .appData),
        ("/Users/me/Library/Containers", .appData), ("/Users/me/Library/Group Containers", .appData),
        ("/Users/me/Library/Mobile Documents", .iCloudDrive),
        ("/Users/me/Library/Mobile Documents/com~apple~CloudDocs", .iCloudDrive),
        ("/System/Volumes/Data/Users/me/Library/Mobile Documents/com~apple~CloudDocs/", .iCloudDrive),
        ("/Users/me/Library/CloudStorage", .cloudStorage), ("/Users/me/Library/CloudStorage/Dropbox", .cloudStorage),
        ("/Users/me/Pictures/Photos Library.photoslibrary/originals/0/a.heic", .photosLibrary),
        ("/Volumes/USB/Old.photoslibrary/database", .photosLibrary),
        ("/Users/me/Library/Mobile Documents/com~apple~CloudDocs/Old.photoslibrary/originals", .photosLibrary),
        ("/System/Library", .system), ("/private/var/vm", .swap),
    ])
    func essential(path: String, kind: ProtectedKind) {
        let verdict = policy.verdict(path: path)
        #expect(verdict == .blocked(kind), "\(path)")
        #expect(verdict.reason == kind.plain)
        #expect(verdict.technical == kind.technical)
    }

    @Test("a single app's folder inside the homes of app data may go", arguments: [
        "/Users/me/Library/Application Support/Jan", "/Users/me/Library/Containers/com.docker.docker", "/Users/me/Library/Caches/Homebrew",
        "/Users/me/Library/Preferences/com.example.plist",
    ])
    func appFolders(path: String) {
        #expect(!policy.verdict(path: path).isBlocked, "\(path)")
    }

    @Test(arguments: [
        "/Users/me/Downloads/old", "/Users/me/Library/Caches/com.example/big.bin", "/usr/local/Cellar/thing",
        "/Applications/Docker.app", "/private/var/folders/ab/cache", "/Users/me/project/node_modules",
        "/System/Volumes/Data/Users/me/Downloads/old", "/Users/other/file", "/opt/homebrew", "/Library/Caches/x",
    ])
    func allowed(path: String) {
        #expect(policy.verdict(path: path) == .allowed, "\(path)")
    }

    @Test(arguments: [
        "/Users/me/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw",
        "/Users/me/Pictures/Photos Library.photoslibrary", "/Users/me/project/.git",
        "/Applications/Docker.app/Contents/Resources/big.bin", "/Users/me/Library/Caches",
    ])
    func warned(path: String) {
        let verdict = policy.verdict(path: path)
        #expect(!verdict.isBlocked && verdict != .allowed, "\(path)")
    }

    @Test("things inside a cloud drive may go, but the dialog says they go from the cloud too", arguments: [
        ("/Users/me/Library/Mobile Documents/com~apple~CloudDocs/old", ProtectedKind.iCloudDrive),
        ("/Users/me/Library/Mobile Documents/com~apple~CloudDocs/project/.git", .iCloudDrive),
        ("/Users/me/Library/CloudStorage/Dropbox/films/a.mkv", .cloudStorage),
    ])
    func insideCloud(path: String, kind: ProtectedKind) {
        #expect(policy.verdict(path: path) == .warning(kind.plain), "\(path)")
        #expect(policy.verdict(path: path, flags: .dataless) == .blocked(.dataless))
    }

    @Test("a listed entry keeps what the protection depends on") func stateFlags() {
        var entry = RawEntry()
        #expect(entry.stateFlags == [])
        entry.isDataless = true
        #expect(policy.verdict(path: "/Users/me/a", flags: entry.stateFlags) == .blocked(.dataless))
        entry.isDataless = false
        entry.isRestricted = true
        #expect(policy.verdict(path: "/Users/me/a", flags: entry.stateFlags) == .blocked(.restricted))
        entry.isRestricted = false
        entry.kind = .symlink
        entry.isSparse = true
        #expect(entry.stateFlags == [.symlink, .sparse])
    }

    @Test("files and folders that are only in iCloud are counted") func inCloud() {
        var freed = FreedSpace()
        var entry = RawEntry()
        freed.add(entry)
        #expect(freed.inCloud == 0)
        entry.isDataless = true
        freed.add(entry)
        entry.kind = .directory
        freed.add(entry)
        #expect(freed.inCloud == 2)
        #expect(freed.files == 2)
    }

    @Test func flagsAndStateBlock() {
        let path = "/Users/me/Downloads/old"
        #expect(policy.verdict(path: path, flags: .restricted).isBlocked)
        #expect(policy.verdict(path: path, flags: .synthetic).isBlocked)
        #expect(policy.verdict(path: path, flags: .dataless).isBlocked)
        #expect(policy.verdict(path: path, flags: [.directory, .locked]).isBlocked)
        #expect(policy.verdict(path: path, flags: .aggregate).isBlocked)
        #expect(policy.verdict(path: path, flags: [.directory, .mountPoint]).isBlocked)
        #expect(policy.verdict(path: path, readOnlyVolume: true).isBlocked)
        #expect(policy.verdict(path: path, flags: [.directory, .clone]) == .allowed)
    }
}

@Suite struct TrashPathTests {
    @Test func bootDiskKeepsTheFullOriginalPath() {
        #expect(TrashPath.target(original: "/Users/x/Downloads/old", mount: "/", home: "/Users/x", uid: 501)
            == "/Users/x/.Trash/Users/x/Downloads/old")
        #expect(TrashPath.target(original: "/Users/x/Downloads/old", mount: "/System/Volumes/Data", home: "/Users/x", uid: 501)
            == "/Users/x/.Trash/Users/x/Downloads/old")
    }

    @Test func otherVolumeKeepsThePathInsideTheVolume() {
        #expect(TrashPath.target(original: "/Volumes/USB/films/a.mkv", mount: "/Volumes/USB", home: "/Users/x", uid: 501)
            == "/Volumes/USB/.Trashes/501/films/a.mkv")
    }

    @Test func madeUpTrashFolderFollowsTheSameRule() {
        #expect(TrashPath.target(original: "/a/b/c", trashRoot: "/t") == "/t/a/b/c")
    }

    @Test func parentsAreListedOutermostFirst() {
        #expect(TrashPath.parents(of: "/t/a/b/c", below: "/t") == ["/t/a", "/t/a/b"])
        #expect(TrashPath.parents(of: "/t/c", below: "/t") == [])
        #expect(TrashPath.parents(of: "/elsewhere/c", below: "/t") == [])
    }
}

@Suite struct TreeReplaceTests {
    private func file(_ id: UInt64, _ size: Int64) -> RawEntry {
        var entry = RawEntry()
        entry.fileID = id
        entry.linkID = id
        entry.allocated = size
        entry.logical = size
        return entry
    }

    private func folder(_ id: UInt64) -> RawEntry {
        var entry = RawEntry()
        entry.kind = .directory
        entry.fileID = id
        return entry
    }

    private func batch(_ entries: [(String, RawEntry)]) -> DirectoryBatch {
        var batch = DirectoryBatch()
        for (name, entry) in entries { batch.append(entry, name: name) }
        return batch
    }

    /// root: a/ (x 3 MB, deep/ (y 5 MB)), b/ (z 7 MB), top 2 MB
    private func sample() -> FileTree {
        var b = TreeBuilder(tree: FileTree(rootPath: "/root", rootName: "root"))
        let top = b.commit(directory: 0, batch: batch([("a", folder(10)), ("b", folder(20)), ("top", file(1, 2 * MB))]))
        let inA = b.commit(directory: top[0].node, batch: batch([("x", file(2, 3 * MB)), ("deep", folder(11))]))
        _ = b.commit(directory: inA[0].node, batch: batch([("y", file(3, 5 * MB))]))
        _ = b.commit(directory: top[1].node, batch: batch([("z", file(4, 7 * MB))]))
        b.finish(at: 100)
        return b.tree
    }

    private func check(_ tree: FileTree) {
        // every folder is the sum of its children, and children are one range that points back at the parent
        for node in 0..<UInt32(tree.count) where tree.flags(of: node).contains(.directory) {
            var sum: Int64 = 0
            for child in tree.children(of: node) {
                #expect(tree.parent[Int(child)] == node)
                sum += tree.size[Int(child)]
            }
            #expect(sum == tree.size[Int(node)], "\(tree.name(of: node))")
        }
    }

    @Test func onlyTheListOfAFolderReadAgainKeepsWhatLiesDeeper() {
        let tree = sample()
        // a/ read again without going into deep/: x grew to 4 MB, a new file n of 1 MB, deep is a stub with the same id
        var again = TreeBuilder(tree: FileTree(rootPath: "/root/a", rootName: "a"))
        let listed = again.commit(directory: 0, batch: batch([("x", file(2, 4 * MB)), ("n", file(9, MB)), ("deep", folder(11))]))
        again.skip(directory: listed[0].node, flag: .locked)
        again.finish(at: 200)
        let result = tree.replacing(tree.resolve(["a"]).node, with: again.tree, keeping: ["deep"])
        #expect(result.stale.isEmpty)
        check(result.tree)
        #expect(result.tree.size[0] == 19 * MB)
        let deep = result.tree.resolve(["a", "deep"])
        #expect(deep.matched == 2 && result.tree.size[Int(deep.node)] == 5 * MB)
        #expect(!result.tree.flags(of: deep.node).contains(.locked))
        #expect(result.tree.resolve(["a", "deep", "y"]).matched == 3)
        #expect(result.tree.resolve(["a", "n"]).matched == 2)

        // the same name, another folder (id 77): reported as stale, its old content is not kept
        var other = TreeBuilder(tree: FileTree(rootPath: "/root/a", rootName: "a"))
        let second = other.commit(directory: 0, batch: batch([("x", file(2, 3 * MB)), ("deep", folder(77))]))
        other.skip(directory: second[0].node, flag: .locked)
        other.finish(at: 300)
        let changed = tree.replacing(tree.resolve(["a"]).node, with: other.tree, keeping: ["deep"])
        #expect(changed.stale == ["deep"])
        #expect(changed.tree.resolve(["a", "deep", "y"]).matched == 2)
    }

    @Test func graftGivesTheSameTreeAsReplacingOnceCompacted() {
        let tree = sample()
        var again = TreeBuilder(tree: FileTree(rootPath: "/root/a", rootName: "a"))
        let listed = again.commit(directory: 0, batch: batch([("x", file(2, 4 * MB)), ("n", file(9, MB)), ("deep", folder(11))]))
        again.skip(directory: listed[0].node, flag: .locked)
        again.finish(at: 200)
        let target = tree.resolve(["a"]).node
        var fast = tree
        #expect(fast.graft(target, with: again.tree, keeping: ["deep"]).isEmpty)
        // usable as it is: totals, paths and parents are right before any compaction
        #expect(fast.size[0] == 19 * MB)
        #expect(fast.resolve(["a", "deep", "y"]).matched == 3)
        #expect(fast.components(of: fast.resolve(["a", "deep", "y"]).node) == ["a", "deep", "y"])
        #expect(fast.count > tree.count)
        let slow = tree.replacing(target, with: again.tree, keeping: ["deep"]).tree
        #expect(fast.compacted() == slow)
        check(fast.compacted())

        // everything below read again, twice in a row
        var deepScan = TreeBuilder(tree: FileTree(rootPath: "/root/b", rootName: "b"))
        _ = deepScan.commit(directory: 0, batch: batch([("z", file(4, 2 * MB)), ("w", file(8, 3 * MB))]))
        deepScan.finish(at: 300)
        _ = fast.graft(fast.resolve(["b"]).node, with: deepScan.tree)
        _ = fast.graft(fast.resolve(["b"]).node, with: deepScan.tree)
        #expect(fast.size[0] == 17 * MB)
        #expect(fast.compacted() == slow.replacing(slow.resolve(["b"]).node, with: deepScan.tree))
    }

    @Test func aFolderReadAgainReplacesItsSubtree() {
        let tree = sample()
        var again = TreeBuilder(tree: FileTree(rootPath: "/root/a", rootName: "a"))
        _ = again.commit(directory: 0, batch: batch([("x", file(2, 3 * MB)), ("new", file(9, 4 * MB))]))
        again.finish(at: 200)
        let result = tree.replacing(tree.resolve(["a"]).node, with: again.tree)
        #expect(result.size[0] == 16 * MB)
        #expect(result.items[0] == 4)
        let a = result.resolve(["a"])
        #expect(a.matched == 1)
        #expect(result.size[Int(a.node)] == 7 * MB)
        #expect(result.fileID[Int(a.node)] == 10)
        #expect(result.resolve(["a", "deep"]).matched == 1)
        #expect(result.resolve(["a", "new"]).matched == 2)
        #expect(result.resolve(["b", "z"]).matched == 2)
        #expect(result.count == 7)
        #expect(result.scannedAt == 100)
        check(result)
    }

    @Test func aNodeThatWentAwayIsDropped() {
        let tree = sample()
        let result = tree.replacing(tree.resolve(["a", "deep"]).node, with: nil)
        #expect(result.size[0] == 12 * MB)
        #expect(result.items[0] == 3)
        #expect(result.resolve(["a", "deep"]).matched == 1)
        #expect(result.size[Int(result.resolve(["a"]).node)] == 3 * MB)
        check(result)
        let noFile = tree.replacing(tree.resolve(["top"]).node, with: nil)
        #expect(noFile.size[0] == 15 * MB)
        check(noFile)
    }

    @Test func theRootCanBeReadAgainButNotDropped() {
        let tree = sample()
        var again = TreeBuilder(tree: FileTree(rootPath: "/root", rootName: "root"))
        _ = again.commit(directory: 0, batch: batch([("only", file(5, 9 * MB))]))
        again.finish(at: 200)
        let result = tree.replacing(0, with: again.tree)
        #expect(result.size[0] == 9 * MB)
        #expect(result.count == 2)
        #expect(tree.replacing(0, with: nil) == tree)
    }

    @Test func unreadableFoldersAreCountedAgain() {
        var b = TreeBuilder(tree: FileTree(rootPath: "/root", rootName: "root"))
        let top = b.commit(directory: 0, batch: batch([("closed", folder(10)), ("open", folder(20))]))
        b.fail(directory: top[0].node)
        _ = b.commit(directory: top[1].node, batch: batch([]))
        b.finish(at: 1)
        #expect(b.tree.unreadableCount == 1)
        var again = TreeBuilder(tree: FileTree(rootPath: "/root/closed", rootName: "closed"))
        _ = again.commit(directory: 0, batch: batch([("f", file(1, 2 * MB))]))
        again.finish(at: 2)
        let result = b.tree.replacing(top[0].node, with: again.tree)
        #expect(result.unreadableCount == 0)
        #expect(!result.flags(of: result.resolve(["closed"]).node).contains(.unreadable))
        #expect(result.size[0] == 2 * MB)
    }
}

@Suite("Folders that could not be read")
struct UnreadableFoldersTests {
    /// Made-up accounts: 501 runs the app, 502 is another person of the Mac, 0 is root, 89 a service account
    @Test("only a folder the user owns is a problem; another account, an admin tool and macOS are normal", arguments: [
        ("/Users/me/Documents/locked", UInt32?(501), UnreadableFolders.Kind.yours),
        ("/Users/me/Library/Mail", 501, .yours),
        ("/private/var/folders/ab/xyz/T/mine", 501, .yours),
        ("/Users/me/unknown", nil, .yours),
        ("/Users/guest2/Desktop", 502, .otherUser),
        ("/Users/guest2/.Trash", 502, .otherUser),
        ("/Users/guest2/Library", nil, .otherUser),
        ("/private/var/folders/cd/abc/C", 502, .otherUser),
        ("/Library/Application Support/SomeVPN/keys", 0, .adminTool),
        ("/Library/Application Support/SecurityAgentX/db", 0, .adminTool),
        ("/Library/Caches/com.vendor.updater", 0, .adminTool),
        ("/opt/sometool/private", 0, .adminTool),
        ("/Library/Application Support/com.apple.TCC", 0, .system),
        ("/Library/Caches/com.apple.iconservices.store", 0, .system),
        ("/Library/Application Support/Apple/Remote Desktop/Client", 0, .system),
        ("/private/var/db/terminus", 0, .system),
        ("/private/var/spool/postfix/private", 89, .system),
        ("/System/Library/AssetsV2/x", 0, .system),
        ("/System/Volumes/Data/.Spotlight-V100", 0, .system),
        ("/private/var/root", 0, .system),
        ("/Users/Shared/closed", 0, .system),
    ])
    func kinds(path: String, owner: UInt32?, kind: UnreadableFolders.Kind) {
        #expect(UnreadableFolders.kind(of: path, owner: owner, me: 501, home: "/Users/me") == kind, "\(path)")
    }

    @Test("every entry is listed, grouped by parent, the biggest group first, filtered by a part of the path")
    func groups() {
        let paths = ["/private/var/db/a", "/private/var/db/b", "/private/var/db/c", "/private/var/root", "/Library/x/y"]
        let groups = UnreadableFolders.groups(paths)
        #expect(groups.map(\.parent) == ["/private/var/db", "/Library/x", "/private/var"])
        #expect(groups[0].paths == ["/private/var/db/a", "/private/var/db/b", "/private/var/db/c"])
        #expect(groups.reduce(0) { $0 + $1.paths.count } == paths.count)
        #expect(UnreadableFolders.groups(paths, filter: "ROOT").map(\.paths) == [["/private/var/root"]])
        let entries = [
            UnreadableFolders.Entry(path: "/Users/me/x", kind: .yours), UnreadableFolders.Entry(path: "/private/var/db/a", kind: .system),
            UnreadableFolders.Entry(path: "/Users/guest2/Desktop", kind: .otherUser),
        ]
        #expect(UnreadableFolders.paths(entries, of: .yours) == ["/Users/me/x"])
        #expect(UnreadableFolders.paths(entries, of: .adminTool).isEmpty)
    }
}
