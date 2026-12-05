import Foundation

/// The words of the app in English (the key) and Russian. One table, checked by a test against every `tr("...")`
/// of the sources. The language is picked once at launch: Settings -> Language, or the language of the Mac
public enum Strings {
    public enum Language: String, CaseIterable, Sendable { case system, english, russian }

    /// What Settings stores under "language"
    public static let russian: Bool = {
        switch Language(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .system {
        case .english: false
        case .russian: true
        case .system: (Locale.preferredLanguages.first ?? "en").hasPrefix("ru")
        }
    }()

    public static func text(_ key: String, russian: Bool) -> String {
        russian ? (ru[key] ?? key) : key
    }
}

/// The text in the language of the app. `%@` and `%lld` in the key take the arguments
public func tr(_ key: String) -> String { Strings.text(key, russian: Strings.russian) }

public func tr(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: Strings.text(key, russian: Strings.russian), arguments: arguments)
}
