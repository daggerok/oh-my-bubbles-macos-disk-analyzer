/// What a node of the tree is and what happened to it during the scan
public struct NodeFlags: OptionSet, Sendable, Hashable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let directory = NodeFlags(rawValue: 1 << 0)
    /// The small files of a folder folded into one record ("N smaller items")
    public static let aggregate = NodeFlags(rawValue: 1 << 1)
    public static let symlink = NodeFlags(rawValue: 1 << 2)
    /// Another volume is mounted here: shown, never entered
    public static let mountPoint = NodeFlags(rawValue: 1 << 3)
    /// In iCloud, not on this Mac: never entered, a scan must not download anything
    public static let dataless = NodeFlags(rawValue: 1 << 4)
    /// The folder could not be read, its size is unknown
    public static let unreadable = NodeFlags(rawValue: 1 << 5)
    /// Skipped on purpose in limited mode (no Full Disk Access)
    public static let locked = NodeFlags(rawValue: 1 << 6)
    /// Shares blocks with other clones of the same data
    public static let clone = NodeFlags(rawValue: 1 << 7)
    /// One of several names of the same inode
    public static let hardLink = NodeFlags(rawValue: 1 << 8)
    public static let sparse = NodeFlags(rawValue: 1 << 9)
    /// Protected by System Integrity Protection (SF_RESTRICTED)
    public static let restricted = NodeFlags(rawValue: 1 << 10)
    /// Made up by the app (system volume, hidden space), not a file
    public static let synthetic = NodeFlags(rawValue: 1 << 11)
    /// Something below this folder is still being read. Never stored in the tree: set on items copied out of it
    public static let scanning = NodeFlags(rawValue: 1 << 12)
    /// A folder Finder shows as one thing (an app, a Photos library). Never stored in the tree: set on items by name
    public static let package = NodeFlags(rawValue: 1 << 13)
}
