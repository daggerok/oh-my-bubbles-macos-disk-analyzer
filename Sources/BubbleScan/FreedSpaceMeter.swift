import BubbleCore
import Darwin
import Foundation

/// Walks the items of a removal on disk and adds up what really comes back (see `FreedSpace`)
public enum FreedSpaceMeter {
    /// How many files and folders lie below `path`, and their space on disk. Read before and after a deletion that
    /// failed, the difference tells what is gone. 0 for a file
    static func contents(of path: String) -> (entries: Int, bytes: Int64) {
        var status = stat()
        guard lstat(path, &status) == 0, status.st_mode & S_IFMT == S_IFDIR else { return (0, 0) }
        let reader = BulkDirectoryReader()
        var batch = DirectoryBatch()
        var folders = [path]
        var (entries, bytes) = (0, Int64(0))
        while let folder = folders.popLast() {
            batch.removeAll()
            _ = reader.read(path: folder, into: &batch)
            entries += batch.entries.count
            for entry in batch.entries {
                if entry.kind != .directory {
                    bytes += entry.allocated
                } else if !entry.isMountPoint, !entry.isDataless {
                    folders.append(folder + "/" + batch.name(of: entry))
                }
            }
        }
        return (entries, bytes)
    }

    /// `paths` are files or folders, none inside another. `cancelled` is asked between folders
    public static func measure(_ paths: [String], cancelled: () -> Bool = { false }) -> FreedSpace? {
        let reader = BulkDirectoryReader()
        var result = FreedSpace()
        var batch = DirectoryBatch()
        var folders: [String] = []
        // single files: listed through their parent folder, one listing per folder
        var wanted: [String: Set<String>] = [:]
        for path in paths {
            var status = stat()
            guard lstat(path, &status) == 0 else { continue }
            if status.st_mode & S_IFMT == S_IFDIR {
                folders.append(path)
            } else {
                wanted[ProtectionPolicy.parent(of: path), default: []].insert(String(path.split(separator: "/").last ?? ""))
            }
        }
        for (parent, names) in wanted {
            if cancelled() { return nil }
            batch.removeAll()
            _ = reader.read(path: parent, into: &batch)
            for entry in batch.entries where names.contains(batch.name(of: entry)) { result.add(entry) }
        }
        while let folder = folders.popLast() {
            if cancelled() { return nil }
            batch.removeAll()
            _ = reader.read(path: folder, into: &batch)
            for entry in batch.entries {
                if entry.kind == .directory {
                    if !entry.isMountPoint, !entry.isDataless { folders.append(folder + "/" + batch.name(of: entry)) }
                } else {
                    result.add(entry)
                }
            }
        }
        return result
    }
}
