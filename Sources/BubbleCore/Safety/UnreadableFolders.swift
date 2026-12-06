/// Folders a scan could not read, told apart by whose they are. Only a folder of the user's own that could not be
/// read is a problem worth a notice; a folder of another account, of an admin tool or of macOS itself is closed on
/// purpose and that is normal
public enum UnreadableFolders {
    public enum Kind: Int, Sendable, Equatable, CaseIterable {
        /// Owned by the user of the app: it should have been readable
        case yours
        /// The home or the temporary files of another account of this Mac
        case otherUser
        /// A program an administrator installed keeps its data closed (a VPN client, a security agent, an updater)
        case adminTool
        /// macOS itself
        case system
    }

    public struct Entry: Sendable, Equatable {
        public var path: String
        public var kind: Kind
        public init(path: String, kind: Kind) {
            self.path = path
            self.kind = kind
        }
    }

    public struct Group: Sendable, Equatable, Identifiable {
        public var parent: String
        public var paths: [String]
        public var id: String { parent }
    }

    /// Where third-party programs keep things outside the home folders
    private static let toolPlaces = ["/Library/Application Support", "/Library/Caches", "/Library/Logs", "/Applications", "/opt", "/usr/local"]

    /// - path: the way the user knows it ("/private/var/db/...", "/Users/me/...")
    /// - owner: the user id the folder belongs to (`st_uid`), nil when even that could not be asked
    /// - me: the user id of whoever runs the app; `home` is "/Users/me"
    public static func kind(of path: String, owner: UInt32?, me: UInt32, home: String) -> Kind {
        if let owner {
            if owner == me { return .yours }
        } else if !home.isEmpty, ProtectionPolicy.isAt(path, home) {
            // nothing is known about it but it sits in the user's own home
            return .yours
        }
        // accounts of people start at 501; below are root and the service accounts of macOS
        if let owner, owner > 500 { return .otherUser }
        if ProtectionPolicy.isAt(path, "/Users"), !ProtectionPolicy.isAt(path, "/Users/Shared"), home.isEmpty || !ProtectionPolicy.isAt(path, home) {
            return .otherUser
        }
        for place in toolPlaces where ProtectionPolicy.isAt(path, place) {
            // Apple's own entries there are named com.apple.*
            let name = path.dropFirst(place.count + 1).split(separator: "/").first.map(String.init) ?? ""
            return name.lowercased().hasPrefix("com.apple.") || name.hasPrefix("Apple") ? .system : .adminTool
        }
        return .system
    }

    public static func paths(_ entries: [Entry], of kind: Kind) -> [String] { entries.filter { $0.kind == kind }.map(\.path) }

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
