/// What `oh-my-bubbles <path>` asks for (owner request R26): a folder becomes the first bubble the way the disk is,
/// a file becomes one bubble that cannot be opened, anything else starts the app as without a path and says so
public enum LaunchTarget: Sendable, Equatable {
    public enum Kind: Sendable { case folder, file }

    case folder(String)
    case file(String)
    /// The text the user typed, for the notice
    case invalid(String)

    /// - given: the argument as typed
    /// - folder: where the command was typed; relative paths start there
    /// - kind: what is at an absolute path after following links, nil when nothing is there
    public static func resolve(_ given: String, from folder: String, home: String, kind: (String) -> Kind?) -> LaunchTarget {
        let path = absolute(given, from: folder, home: home)
        switch kind(path) {
        case .folder: return .folder(path)
        case .file: return .file(path)
        case nil: return .invalid(given)
        }
    }

    /// `~` and `~/x` are the home folder, a relative path starts in `folder`; `.` and `..` are worked out and a
    /// slash at the end goes away
    public static func absolute(_ given: String, from folder: String, home: String) -> String {
        var start = given
        if given == "~" { start = home } else if given.hasPrefix("~/") { start = home + "/" + given.dropFirst(2) }
        if !start.hasPrefix("/") { start = folder + "/" + start }
        var parts: [Substring] = []
        for part in start.split(separator: "/") where part != "." {
            if part == ".." { _ = parts.popLast() } else { parts.append(part) }
        }
        return "/" + parts.joined(separator: "/")
    }
}
