/// Folders a scan could not read, told apart: what only macOS may read is normal, what is the user's own is a problem
public enum UnreadableFolders {
    public enum Kind: Sendable, Equatable { case system, yours }

    public struct Group: Sendable, Equatable, Identifiable {
        public var parent: String
        public var paths: [String]
        public var id: String { parent }
    }

    private static let userPlaces = ["/Users", "/Volumes", "/Applications", "/opt", "/usr/local"]

    /// `path` the way the user knows it ("/private/var/db/...", "/Users/me/..."); `home` is "/Users/me"
    public static func kind(of path: String, home: String) -> Kind {
        if !home.isEmpty, ProtectionPolicy.isAt(path, home) { return .yours }
        for place in userPlaces where ProtectionPolicy.isAt(path, place) { return .yours }
        return .system
    }

    public static func split(_ paths: [String], home: String) -> (yours: [String], system: [String]) {
        var yours: [String] = [], system: [String] = []
        for path in paths { if kind(of: path, home: home) == .yours { yours.append(path) } else { system.append(path) } }
        return (yours, system)
    }

    /// By parent folder, the parent with most entries first; `filter` keeps paths that hold the text, any case
    public static func groups(_ paths: [String], filter: String = "") -> [Group] {
        let wanted = filter.lowercased()
        var byParent: [String: [String]] = [:]
        for path in paths where wanted.isEmpty || path.lowercased().contains(wanted) {
            byParent[ProtectionPolicy.parent(of: path), default: []].append(path)
        }
        return byParent.map { Group(parent: $0.key, paths: $0.value.sorted()) }
            .sorted { ($0.paths.count, $1.parent) > ($1.paths.count, $0.parent) }
    }
}
