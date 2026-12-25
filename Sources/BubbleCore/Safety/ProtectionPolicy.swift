/// May this path be removed by the app
public enum Protection: Equatable, Sendable {
    case allowed
    /// Allowed, but the dialog says this first
    case warning(String)
    /// Never removed, whatever the UI asked for
    case blocked(ProtectedKind)

    public var isBlocked: Bool {
        if case .blocked = self { return true }
        return false
    }

    public var reason: String? {
        switch self {
        case .allowed: nil
        case .warning(let text): text
        case .blocked(let kind): kind.plain
        }
    }

    /// The second line of a refusal: what a technical person calls the place
    public var technical: String? {
        if case .blocked(let kind) = self { return kind.technical }
        return nil
    }
}

/// The one place that knows what is never removed. Pure: a path and the flags of the scan in, a verdict out.
/// The remover asks it again right before touching anything
public struct ProtectionPolicy: Sendable {
    /// "/Users/me"
    public var home: String
    /// The bundle of the running app, "" when it runs as a bare binary
    public var appPath: String

    public init(home: String, appPath: String = "") {
        self.home = home.count > 1 && home.hasSuffix("/") ? String(home.dropLast()) : home
        self.appPath = appPath.count > 1 && appPath.hasSuffix("/") ? String(appPath.dropLast()) : appPath
    }

    private static let homeFolders = [
        "Library", "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public", "Applications",
    ]
    private static let essential: [(String, ProtectedKind)] = [
        ("Library/Mail", .mail), ("Library/Messages", .messages), ("Library/Keychains", .keychains),
        ("Library/Calendars", .calendarsContacts), ("Library/Application Support/AddressBook", .calendarsContacts),
        ("Library/Safari", .safari), ("Library/Photos", .photosData), (".ssh", .sshKeys),
    ]
    private static let dataHomes: [(String, ProtectedKind)] = [
        ("Library/Preferences", .preferences), ("Library/Application Support", .appData), ("Library/Containers", .appData),
        ("Library/Group Containers", .appData),
    ]
    private static let cloudHomes: [(String, ProtectedKind)] = [
        ("Library/Mobile Documents", .iCloudDrive), ("Library/CloudStorage", .cloudStorage),
    ]
    private static let containers: Set<String> = [
        "/Applications", "/Library", "/Users", "/Users/Shared", "/Volumes", "/opt", "/cores", "/usr/local",
        "/private", "/private/var", "/private/etc", "/private/tmp", "/etc", "/var", "/tmp", "/home",
    ]
    private static let rootStores: Set<String> = [
        "/.Spotlight-V100", "/.fseventsd", "/.DocumentRevisions-V100", "/.Trashes", "/.TemporaryItems", "/.vol",
        "/.file", "/.nofollow", "/.resolve",
    ]

    public func verdict(path original: String, flags: NodeFlags = [], readOnlyVolume: Bool = false) -> Protection {
        var path = original.count > 1 && original.hasSuffix("/") ? String(original.dropLast()) : original
        guard path.hasPrefix("/") else { return .blocked(.notAPath) }
        if path.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0 == ".." || $0 == "." }) {
            return .blocked(.notAPath)
        }
        // the Data volume shows the same folders as "/" does
        if path == PathDisplay.dataVolume { return .blocked(.disk) }
        if path.hasPrefix(PathDisplay.dataVolume + "/") { path = String(path.dropFirst(PathDisplay.dataVolume.count)) }
        let name = path.split(separator: "/").last.map(String.init) ?? ""

        if !flags.isDisjoint(with: [.synthetic, .aggregate]) { return .blocked(.notSingle) }
        if flags.contains(.mountPoint) { return .blocked(.mountPoint) }
        if flags.contains(.restricted) { return .blocked(.restricted) }
        if flags.contains(.dataless) { return .blocked(.dataless) }
        if flags.contains(.locked) { return .blocked(.locked) }
        if readOnlyVolume { return .blocked(.readOnly) }
        if path == "/" { return .blocked(.disk) }
        for system in ["/System", "/bin", "/sbin"] where Self.isAt(path, system) { return .blocked(.system) }
        if path == "/usr" || (Self.isAt(path, "/usr") && !path.hasPrefix("/usr/local/") && path != "/usr/local") {
            return .blocked(.system)
        }
        if Self.isAt(path, "/private/var/vm") { return .blocked(.swap) }
        if Self.rootStores.contains(path) { return .blocked(.systemStore) }
        if Self.containers.contains(path) { return .blocked(.standardFolder) }
        if !home.isEmpty, home != "/" {
            if path == home { return .blocked(.home) }
            if Self.isAt(path, home + "/.Trash") { return .blocked(.trash) }
            for folder in Self.homeFolders where path == home + "/" + folder {
                return .blocked(.standardFolder)
            }
            // what apps cannot live without: never removed, whole or in part
            for (folder, kind) in Self.essential where Self.isAt(path, home + "/" + folder) { return .blocked(kind) }
            // the homes of app data: the place itself stays, a single app's folder inside may go (with a warning)
            for (folder, kind) in Self.dataHomes where path == home + "/" + folder { return .blocked(kind) }
        }
        if !appPath.isEmpty, Self.isAt(path, appPath) || Self.isAt(appPath, path) {
            return .blocked(.appItself)
        }
        // Photos keeps a database of these files: taking one out behind its back breaks the library
        if path.contains(".photoslibrary/") { return .blocked(.photosLibrary) }
        // the place itself and each drive in it (all of iCloud Drive, all of Dropbox) stay; deeper things may go, but
        // they go from the cloud too, and that is said before any other warning
        if !home.isEmpty, home != "/" {
            for (folder, kind) in Self.cloudHomes where Self.isAt(path, home + "/" + folder) {
                let place = home + "/" + folder
                return path == place || Self.parent(of: path) == place ? .blocked(kind) : .warning(kind.plain)
            }
        }

        if name == "Docker.raw" { return .warning(tr("Docker.raw holds all Docker images and containers")) }
        if name.hasSuffix(".photoslibrary") { return .warning(tr("This is a Photos library with all its pictures")) }
        if name == ".git" { return .warning(tr("A .git folder holds the whole history of its project")) }
        if path.contains(".app/") { return .warning(tr("A file inside an app: remove the whole app instead")) }
        if !home.isEmpty, Self.parent(of: path) == home + "/Library" {
            return .warning(tr("A folder of your Library: apps keep their data and settings here"))
        }
        return .allowed
    }

    /// `path` is `folder` or lies inside it
    public static func isAt(_ path: String, _ folder: String) -> Bool {
        path == folder || path.hasPrefix(folder == "/" ? "/" : folder + "/")
    }

    public static func parent(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return slash == path.startIndex ? "/" : String(path[..<slash])
    }
}
