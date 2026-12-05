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

    public static func join(_ root: String, _ components: [String]) -> String {
        components.isEmpty ? root : (root == "/" ? "" : root) + "/" + components.joined(separator: "/")
    }
}
