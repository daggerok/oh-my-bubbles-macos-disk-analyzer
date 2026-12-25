import BubbleCore
import Darwin
import Foundation

/// A file as the duplicate search saw it. An edit in place keeps the file id, but not the size and the time
public struct FileStamp: Sendable, Equatable {
    public var path: String
    /// Bytes of content
    public var size: Int64
    /// Seconds, clamped the way the scan keeps them
    public var mtime: UInt32

    public init(path: String, size: Int64, mtime: UInt32) {
        self.path = path
        self.size = size
        self.mtime = mtime
    }

    /// False also when the file is gone
    public var isCurrent: Bool {
        var status = stat()
        guard lstat(path, &status) == 0, status.st_mode & S_IFMT == S_IFREG else { return false }
        return Int64(status.st_size) == size && UInt32(clamping: status.st_mtimespec.tv_sec) == mtime
    }
}

/// One thing to remove: where it is, and what the scan knew about it
public struct RemovalItem: Sendable, Equatable {
    /// Full path the way the user knows it (/Users/me/Downloads/old)
    public var path: String
    /// File id seen by the scan, 0 when unknown; a different file at the same path is never removed
    public var fileID: UInt64
    public var size: Int64
    public var flags: NodeFlags
    /// Removed as a duplicate: the copies that go and the ones that stay for them must still be what the search saw
    public var unchanged: [FileStamp]

    public init(path: String, fileID: UInt64 = 0, size: Int64 = 0, flags: NodeFlags = [], unchanged: [FileStamp] = []) {
        self.path = path
        self.fileID = fileID
        self.size = size
        self.flags = flags
        self.unchanged = unchanged
    }
}

public struct RemovalOutcome: Sendable, Equatable {
    public var path: String
    public var size: Int64
    public var trash: String?
    /// nil when it went fine
    public var error: String?
    /// Deleting for good stopped halfway: a part is gone (`size` says how much), the rest is still at `path`
    public var partial = false
    /// The files are as the fields above say, but the removal log does not know about it
    public var logError: String?
}

/// Moves things to the Trash under their full original path, or deletes them for good. Every path is checked again
/// right before it is touched; anything the protection policy blocks is refused even if the UI let it through
public struct Remover: Sendable {
    public var policy: ProtectionPolicy
    public var log: RemovalLog
    public var home: String
    public var uid: UInt32 = getuid()
    /// A made-up Trash folder instead of the real one (tests, `--trash-root`)
    public var trashRoot: String?
    /// When set, nothing outside this folder is ever removed (tests, `--root`)
    public var allowedRoot: String?
    /// Log what would be done, touch nothing
    public var dryRun = false
    /// The flags of a file on disk. Replaced only by tests: nobody can make a dataless file by hand
    var fileFlags: @Sendable (stat) -> UInt32 = { $0.st_flags }

    public init(policy: ProtectionPolicy, log: RemovalLog, home: String) {
        self.policy = policy
        self.log = log
        self.home = home
    }

    /// Where `path` would land in the Trash, nil when its volume cannot be told
    public func trashTarget(for path: String) -> String? {
        if let trashRoot { return TrashPath.target(original: path, trashRoot: trashRoot) }
        guard var info = volume(of: path) else { return nil }
        let mount = withUnsafeBytes(of: &info.f_mntonname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        return TrashPath.target(original: path, mount: mount, home: home, uid: uid)
    }

    private func trashFolder(for path: String) -> String? {
        if let trashRoot { return trashRoot }
        guard var info = volume(of: path) else { return nil }
        let mount = withUnsafeBytes(of: &info.f_mntonname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        return TrashPath.root(mount: mount, home: home, uid: uid)
    }

    /// The volume the item itself lies on. `statfs` follows a link, so a link is asked about through its folder:
    /// what it points to may be on another disk, or nowhere at all
    private func volume(of path: String) -> statfs? {
        var status = stat()
        let isLink = lstat(path, &status) == 0 && status.st_mode & S_IFMT == S_IFLNK
        var info = statfs()
        return statfs(isLink ? ProtectionPolicy.parent(of: path) : path, &info) == 0 ? info : nil
    }

    /// Why this item will not be removed, nil when it can be. Asked by the second dialog and again by `remove`
    public func refusal(for item: RemovalItem, mode: RemovalMode) -> String? {
        let path = item.path
        if let allowedRoot, !path.hasPrefix(allowedRoot + "/") { return tr("Outside %@: never removed in this mode", allowedRoot) }
        let readOnly = volume(of: path).map { $0.f_flags & UInt32(MNT_RDONLY) != 0 } ?? false
        if case .blocked(let kind) = policy.verdict(path: path, flags: item.flags, readOnlyVolume: readOnly) { return kind.plain }
        var status = stat()
        guard lstat(path, &status) == 0 else { return tr("No longer there") }
        if item.fileID != 0, UInt64(status.st_ino) != item.fileID { return tr("Changed since the scan: scan again first") }
        // the disk, not the scan, has the last word: a file can leave this Mac for iCloud after it was listed
        let onDisk = fileFlags(status)
        if onDisk & UInt32(SF_DATALESS) != 0 { return ProtectedKind.dataless.plain }
        if onDisk & UInt32(SF_RESTRICTED) != 0 { return ProtectedKind.restricted.plain }
        if let changed = item.unchanged.first(where: { !$0.isCurrent }) { return tr("Changed since the duplicate search: %@", changed.path) }
        if access(ProtectionPolicy.parent(of: path), W_OK) != 0 { return tr("Needs administrator rights") }
        guard mode == .trash else { return nil }
        guard let target = trashTarget(for: path), let folder = trashFolder(for: path) else { return tr("No Trash for this volume") }
        var existing = stat()
        if lstat(target, &existing) == 0 { return tr("Already in the Trash at %@: empty the Trash or move it first", target) }
        // a rename never copies: the Trash folder must be on the same volume as the item
        var probe = folder
        while lstat(probe, &existing) != 0, probe.count > 1 { probe = ProtectionPolicy.parent(of: probe) }
        if existing.st_dev != status.st_dev { return tr("The Trash is on another volume") }
        return nil
    }

    /// Removes the items one by one and writes the log. Nothing is thrown: every item gets its own outcome
    public func remove(_ items: [RemovalItem], mode: RemovalMode) -> [RemovalOutcome] {
        let batch = UUID().uuidString
        var outcomes: [RemovalOutcome] = []
        var records: [RemovalRecord] = []
        for item in items {
            var outcome = RemovalOutcome(path: item.path, size: item.size, trash: nil, error: refusal(for: item, mode: mode))
            var record = RemovalRecord(
                date: Date(), batch: batch, kind: dryRun ? .dryRun : .removed, mode: mode, original: item.path, trash: nil,
                size: item.size)
            if outcome.error == nil {
                if mode == .trash, let target = trashTarget(for: item.path), let folder = trashFolder(for: item.path) {
                    outcome.trash = target
                    record.trash = target
                    if !dryRun { outcome.error = move(item.path, to: target, below: folder, created: &record.createdFolders) }
                } else if !dryRun {
                    deleteForGood(item.path, &outcome)
                    record.size = outcome.size
                    if outcome.partial { record.partial = true }
                }
            }
            if outcome.error == nil || outcome.partial { records.append(record) }
            outcomes.append(outcome)
        }
        write(records, for: &outcomes)
        return outcomes
    }

    /// The system deletes a folder file by file, so an error can come when a part is already gone
    private func deleteForGood(_ path: String, _ outcome: inout RemovalOutcome) {
        let before = FreedSpaceMeter.contents(of: path)
        do { try FileManager.default.removeItem(atPath: path) } catch {
            // gone all the same: that is what was asked for
            guard RemovalLog.exists(path) else { return }
            outcome.error = (error as NSError).localizedFailureReason ?? error.localizedDescription
            let after = FreedSpaceMeter.contents(of: path)
            guard after.entries < before.entries else { return }
            outcome.partial = true
            outcome.size = max(0, before.bytes - after.bytes)
        }
    }

    /// Writes the log. A failure is told apart from what happened to the files: those stay as they are
    private func write(_ records: [RemovalRecord], for outcomes: inout [RemovalOutcome]) {
        do { try log.append(records) } catch {
            for index in outcomes.indices where outcomes[index].error == nil || outcomes[index].partial {
                outcomes[index].logError = tr("The removal log could not be written: Undo and Removed items will miss this")
            }
        }
    }

    private func move(_ path: String, to target: String, below folder: String, created: inout [String]) -> String? {
        var status = stat()
        if let shared = TrashPath.shared(of: folder), lstat(shared, &status) != 0 {
            guard mkdir(shared, 0o700) == 0 else {
                return tr("Cannot create %@: %@", shared, String(cString: strerror(errno)))
            }
            // the mode macOS gives it. FAT and ExFAT keep no modes: there it stays as it is
            chmod(shared, 0o1311)
        }
        for parent in [folder] + TrashPath.parents(of: target, below: folder) where lstat(parent, &status) != 0 {
            guard mkdir(parent, 0o700) == 0 else {
                let reason = String(cString: strerror(errno))
                for made in created.reversed() { rmdir(made) }
                created = []
                return tr("Cannot create %@: %@", parent, reason)
            }
            if parent != folder { created.append(parent) }
        }
        // never overwrites: fails when something appeared at the target meanwhile
        let failure = Self.rename(path, to: target)
        guard failure == 0 else {
            let reason = String(cString: strerror(failure))
            for made in created.reversed() { rmdir(made) }
            created = []
            return reason
        }
        return nil
    }

    /// Moves without overwriting. Returns 0 or the errno
    private static func rename(_ path: String, to target: String) -> Int32 {
        if renamex_np(path, target, UInt32(RENAME_EXCL)) == 0 { return 0 }
        guard errno == ENOTSUP else { return errno }
        // ExFAT cannot refuse an existing target by itself: looked at right before the plain rename instead
        var status = stat()
        if lstat(target, &status) == 0 { return EEXIST }
        guard errno == ENOENT else { return errno }
        return Darwin.rename(path, target) == 0 ? 0 : errno
    }

    public var canUndo: Bool { !dryRun && !lastUndoable().isEmpty }

    /// Only what this remover can really put back: a window opened on one folder never offers the removals of others
    private func lastUndoable() -> [RemovalRecord] { log.lastUndoable(inside: allowedRoot) }

    /// Puts the items of the last removal to the Trash back where they were
    public func undoLast() -> [RemovalOutcome] { putBack(lastUndoable()) }

    /// Puts these removed items back where they were; each gets its own outcome. Only what really came back is
    /// written to the log as undone: the rest stays in the list and can be tried again
    public func putBack(_ records: [RemovalRecord]) -> [RemovalOutcome] {
        var outcomes: [RemovalOutcome] = []
        var undone: [RemovalRecord] = []
        for record in records.reversed() {
            var outcome = RemovalOutcome(path: record.original, size: record.size, trash: record.trash, error: nil)
            var status = stat()
            if let allowedRoot, !record.original.hasPrefix(allowedRoot + "/") {
                outcome.error = tr("Outside %@", allowedRoot)
            } else if let trash = record.trash {
                if lstat(record.original, &status) == 0 {
                    outcome.error = tr("Something else is at %@ now", record.original)
                } else if lstat(trash, &status) != 0 {
                    outcome.error = tr("No longer in the Trash")
                } else if !dryRun {
                    try? FileManager.default.createDirectory(
                        atPath: ProtectionPolicy.parent(of: record.original), withIntermediateDirectories: true)
                    let failure = Self.rename(trash, to: record.original)
                    if failure != 0 {
                        outcome.error = String(cString: strerror(failure))
                    } else {
                        // only the folders this removal created, and only when nothing else moved in
                        for made in record.createdFolders.reversed() { rmdir(made) }
                    }
                }
            } else {
                outcome.error = tr("Deleted permanently")
            }
            if outcome.error == nil, !dryRun {
                var entry = record
                entry.kind = .undone
                entry.date = Date()
                undone.append(entry)
            }
            outcomes.append(outcome)
        }
        write(undone, for: &outcomes)
        return outcomes
    }

    // MARK: the Trash (owner request R28)

    /// The Trash folders this remover puts things into: the made-up one of a check, else the Trash of the home
    /// volume and of every other mounted volume that has one for this user
    public func trashRoots() -> [String] {
        if let trashRoot { return [trashRoot] }
        var roots = [home + "/.Trash"]
        for volume in (try? FileManager.default.contentsOfDirectory(atPath: "/Volumes")) ?? [] {
            let root = "/Volumes/" + volume + "/.Trashes/\(uid)"
            if RemovalLog.exists(root) { roots.append(root) }
        }
        return roots
    }

    /// True when `path` lies inside one of the Trash folders: the only place the two actions below delete in
    public func isInTrash(_ path: String) -> Bool {
        guard !path.contains("/../"), !path.hasSuffix("/..") else { return false }
        return trashRoots().contains { path.hasPrefix($0 + "/") && path.count > $0.count + 1 }
    }

    /// Deletes for good the items this app moved to the Trash, and the folders it made there for them when they
    /// are left empty. Nothing outside a Trash folder is ever touched
    public func purge(_ records: [RemovalRecord]) -> [RemovalOutcome] {
        var outcomes: [RemovalOutcome] = []
        var purged: [RemovalRecord] = []
        for record in records {
            var outcome = RemovalOutcome(path: record.original, size: record.size, trash: record.trash, error: nil)
            if let trash = record.trash, isInTrash(trash) {
                if !RemovalLog.exists(trash) {
                    outcome.error = tr("No longer in the Trash")
                } else if !dryRun {
                    do {
                        try FileManager.default.removeItem(atPath: trash)
                        for made in record.createdFolders.reversed() where isInTrash(made) { rmdir(made) }
                    } catch {
                        outcome.error = (error as NSError).localizedFailureReason ?? error.localizedDescription
                    }
                }
            } else {
                outcome.error = tr("Not in the Trash")
            }
            if outcome.error == nil, !dryRun {
                var entry = record
                entry.kind = .purged
                entry.date = Date()
                purged.append(entry)
            }
            outcomes.append(outcome)
        }
        try? log.append(purged)
        return outcomes
    }

    /// Deletes for good everything that lies in the Trash folders, whoever put it there. Returns what failed
    public func emptyTrash() -> [String] {
        var failures: [String] = []
        for root in trashRoots() {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [] {
                let path = root + "/" + name
                guard isInTrash(path), !dryRun else { continue }
                do { try FileManager.default.removeItem(atPath: path) } catch {
                    failures.append(tr("%@: %@", name, (error as NSError).localizedFailureReason ?? error.localizedDescription))
                }
            }
        }
        return failures
    }

    /// Bytes the Trash folders hold on disk
    public func trashSize() -> Int64 {
        var total: Int64 = 0
        for root in trashRoots() {
            guard let walker = FileManager.default.enumerator(
                at: URL(filePath: root), includingPropertiesForKeys: [.totalFileAllocatedSizeKey], options: []) else { continue }
            for case let url as URL in walker {
                total += Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }
}
