/// Where a removed item lands (owner requirement R11): the Trash folder plus the full original path, nothing else.
/// `/Users/x/Downloads/old` -> `~/.Trash/Users/x/Downloads/old`
public enum TrashPath {
    /// The Trash folder for an item on the volume mounted at `mount`: the home Trash on the boot disk,
    /// `<volume>/.Trashes/<uid>` elsewhere
    public static func root(mount: String, home: String, uid: UInt32) -> String {
        isBootVolume(mount) ? home + "/.Trash" : (mount == "/" ? "" : mount) + "/.Trashes/\(uid)"
    }

    /// The exact place of `original` in the Trash. On another volume the path inside that volume is kept
    public static func target(original: String, mount: String, home: String, uid: UInt32) -> String {
        let root = root(mount: mount, home: home, uid: uid)
        if isBootVolume(mount) { return root + original }
        return root + (original.hasPrefix(mount + "/") ? String(original.dropFirst(mount.count)) : original)
    }

    /// With a made-up Trash folder (tests, `--trash-root`): the same rule under that folder
    public static func target(original: String, trashRoot: String) -> String { trashRoot + original }

    /// The folder all users of another volume share for their Trashes, nil when `root` is not inside one.
    /// A volume nobody trashed anything on yet does not have it
    public static func shared(of root: String) -> String? {
        let parent = ProtectionPolicy.parent(of: root)
        return parent.hasSuffix("/.Trashes") ? parent : nil
    }

    public static func isBootVolume(_ mount: String) -> Bool { mount == "/" || mount == PathDisplay.dataVolume }

    /// Folders between `root` (not included) and `target` (not included), outermost first
    public static func parents(of target: String, below root: String) -> [String] {
        guard target.hasPrefix(root + "/") else { return [] }
        var result: [String] = []
        var current = ProtectionPolicy.parent(of: target)
        while current.count > root.count {
            result.append(current)
            current = ProtectionPolicy.parent(of: current)
        }
        return result.reversed()
    }
}
