/// Paths the way the user knows them. The scan walks the Data volume (/System/Volumes/Data/Users/...), macOS shows
/// the same folders through firmlinks (/Users/...)
public enum PathDisplay {
    public static let dataVolume = "/System/Volumes/Data"

    /// Lines of /usr/share/firmlinks: "<path on the system volume><tab><path inside the Data volume>"
    public static func firmlinks(parsing text: String) -> [String] {
        text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t")
            guard let first = parts.first, first.hasPrefix("/") else { return nil }
            return String(first)
        }
    }

    /// Drops the Data volume prefix when a firmlink leads to the same place, keeps the real path otherwise
    public static func friendly(_ path: String, firmlinks: [String]) -> String {
        guard path.hasPrefix(dataVolume + "/") else { return path }
        let rest = String(path.dropFirst(dataVolume.count))
        for link in firmlinks where rest == link || rest.hasPrefix(link + "/") { return rest }
        return path
    }

    /// "~/Library/Caches" instead of "/Users/me/Library/Caches"
    public static func tilde(_ path: String, home: String) -> String {
        guard !home.isEmpty, home != "/" else { return path }
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// Shortens a path to about `limit` characters by cutting out the middle
    public static func middle(_ path: String, limit: Int) -> String {
        guard path.count > limit, limit > 8 else { return path }
        let head = (limit - 3) / 2
        let tail = limit - 3 - head
        return path.prefix(head) + "..." + path.suffix(tail)
    }

    public static func join(_ root: String, _ components: [String]) -> String {
        components.isEmpty ? root : (root == "/" ? "" : root) + "/" + components.joined(separator: "/")
    }
}
