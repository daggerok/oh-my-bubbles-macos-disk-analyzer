/// What to read again after the file system reported changes (FSEvents gives folders whose content changed).
/// Pure: paths in, the short list of folders to rescan out
public enum ChangePlan {
    /// More reported folders than this (after a long time away) and a full scan is the faster answer
    public static let fullScanAbove = 20000
    /// More folders to read than this and a full scan is the faster answer too
    public static let fullScanAbovePlanned = 3000
    /// A changed folder with at most this many files below is simply read again in full; a bigger one gets only
    /// its own list read (what lies deeper is kept, or reported on its own)
    public static let small = 5000

    /// What to do when following the disk cannot keep the picture true: too many folders changed while the app was
    /// closed, the file system dropped events, or the history of changes is gone
    public enum Overflow: Equatable, Sendable {
        /// Read the whole disk again, now
        case scanAll
        /// Keep the picture and tell the user it is old; the disk is read again only when asked (Cmd-Shift-R)
        case keepAndTell
    }

    /// A whole-disk scan starts by itself only when there is no picture at all, or the user turned "Refresh the
    /// picture automatically" on (owner request R27; off by default). `sinceWholeScan`: seconds since the last one
    /// ended, nil when there was none in this launch; right after one the picture is only marked old, or a disk
    /// that is always busy would be read whole again and again
    public static func overflow(hasPicture: Bool, automatic: Bool, sinceWholeScan: Double? = nil) -> Overflow {
        guard hasPicture else { return .scanAll }
        return automatic && (sinceWholeScan ?? .infinity) >= wholeScanPause ? .scanAll : .keepAndTell
    }

    /// Seconds between the end of a whole-disk scan and the next one that may start by itself
    public static let wholeScanPause: Double = 600

    public struct Step: Equatable, Sendable {
        public var path: [String]
        /// Only the list of the folder itself; false: everything below it
        public var shallow: Bool

        public init(path: [String], shallow: Bool) {
            self.path = path
            self.shallow = shallow
        }
    }

    /// The folders reported so far, as components below the scan root
    public struct Changes: Equatable, Sendable {
        /// Their own list changed
        public var folders: Set<[String]>
        /// Anything below them may have changed: read in full whatever their size
        public var whole: Set<[String]>

        public init(folders: Set<[String]> = [], whole: Set<[String]> = []) {
            self.folders = folders
            self.whole = whole
        }

        public var isEmpty: Bool { folders.isEmpty && whole.isEmpty }
        public var count: Int { folders.union(whole).count }

        public mutating func formUnion(_ other: Changes) {
            folders.formUnion(other.folders)
            whole.formUnion(other.whole)
        }
    }

    /// What to read for these changed folders. `files` tells how many files the picture has below a folder, nil
    /// when it does not know the folder (it is new: its nearest known parent gets its list read)
    public static func plan(_ changes: Changes, files: ([String]) -> Int?) -> [Step] {
        var deep = Set<[String]>()
        var shallow = Set<[String]>()
        for path in changes.folders.union(changes.whole) {
            if let count = files(path) {
                if count <= small || changes.whole.contains(path) { deep.insert(path) } else { shallow.insert(path) }
            } else {
                // not in the picture yet: the list of the nearest folder that is shows it, and reads it in full
                var known = path
                while !known.isEmpty, files(known) == nil { known.removeLast() }
                if let count = files(known), count <= small { deep.insert(known) } else { shallow.insert(known) }
            }
        }
        let whole = folders(deep, limit: Int.max)
        let covered = Set(whole)
        func inside(_ path: [String]) -> Bool {
            var prefix = path
            while true {
                if covered.contains(prefix) { return true }
                if prefix.isEmpty { return false }
                prefix.removeLast()
            }
        }
        var steps = shallow.filter { !inside($0) }.map { Step(path: $0, shallow: true) }
        steps += whole.map { Step(path: $0, shallow: false) }
        return steps.sorted { $0.path.count != $1.path.count ? $0.path.count < $1.path.count : $0.path.lexicographicallyPrecedes($1.path) }
    }

    /// The folder of an event as components below the scan root; nil when it lies outside.
    /// The boot disk is scanned at its Data volume while events may name the same folder through `/`
    public static func components(of path: String, root: String, dataVolume: String) -> [String]? {
        var rest: Substring
        if path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/") {
            rest = path.dropFirst(root.count)
        } else if root == dataVolume, !path.hasPrefix("/System/Volumes/") {
            rest = Substring(path)
        } else {
            return nil
        }
        return rest.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    }

    /// Places that change all the time and tell the user nothing: reading them again and again would never end
    public static func isNoise(_ components: [String], bundleID: String) -> Bool {
        if components.contains(where: { $0 == ".fseventsd" || $0 == ".Spotlight-V100" || $0 == ".DocumentRevisions-V100" || $0 == ".TemporaryItems" }) {
            return true
        }
        if !bundleID.isEmpty, components.contains(bundleID) { return true }
        for prefix in [["private", "var", "folders"], ["private", "var", "log"], ["private", "var", "db"], ["private", "tmp"], ["private", "var", "tmp"]]
        where components.starts(with: prefix) {
            return true
        }
        return false
    }

    /// The folders to read again: nothing twice, nothing inside another folder of the list, at most `limit`
    /// (the deepest ones give way to their parents until the list is short enough)
    public static func folders(_ changed: Set<[String]>, limit: Int = 48) -> [[String]] {
        var kept = Set<[String]>()
        func cover(_ list: Set<[String]>) -> Set<[String]> {
            var result = Set<[String]>()
            for path in list.sorted(by: { $0.count < $1.count }) {
                var covered = false
                var prefix = path
                while !prefix.isEmpty {
                    prefix.removeLast()
                    if result.contains(prefix) {
                        covered = true
                        break
                    }
                }
                if !covered { result.insert(path) }
            }
            return result
        }
        kept = cover(changed)
        while kept.count > max(limit, 1) {
            let deepest = kept.map(\.count).max() ?? 0
            guard deepest > 0 else { break }
            kept = cover(Set(kept.map { $0.count == deepest ? Array($0.dropLast()) : $0 }))
        }
        return kept.sorted { $0.count != $1.count ? $0.count < $1.count : $0.lexicographicallyPrecedes($1) }
    }
}
