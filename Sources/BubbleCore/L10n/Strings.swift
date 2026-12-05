import Foundation
import Observation

/// The words of the app. The key is the English text; the tables are `Resources/en.lproj/Localizable.strings` and
/// `Resources/ru.lproj/Localizable.strings` (a test fails when a key of the sources is missing in either).
/// The language changes while the app runs: `tr` reads it through Observation, so every view that shows a text
/// draws again by itself
public enum Strings {
    public enum Language: String, CaseIterable, Sendable {
        case english, russian

        /// The name of its `.lproj` folder
        public var code: String { self == .english ? "en" : "ru" }
        /// Its own name, never translated
        public var title: String { self == .english ? "English" : "Русский" }
    }

    /// Which form of a text a count takes. English uses `one` and `other`; Russian `one`, `few` and `many`
    public enum Plural: String, Sendable { case one, few, many, other }

    final class Box: Observable, @unchecked Sendable {
        private let registrar = ObservationRegistrar()
        private let lock = NSLock()
        private var language = Language.english
        private var tables: [Language: [String: String]] = [:]
        /// What the views depend on
        var revision: Int { 0 }

        func read() -> (Language, [String: String]) {
            registrar.access(self, keyPath: \.revision)
            lock.lock()
            defer { lock.unlock() }
            return (language, tables[language] ?? [:])
        }

        func change(_ body: (inout Language, inout [Language: [String: String]]) -> Void) {
            registrar.withMutation(of: self, keyPath: \.revision) {
                lock.lock()
                body(&language, &tables)
                lock.unlock()
            }
        }
    }

    static let box = Box()

    public static var language: Language { box.read().0 }

    /// Every text of the app follows at once
    public static func use(_ language: Language) { box.change { current, _ in current = language } }

    public static func load(_ table: [String: String], for language: Language) { box.change { _, tables in tables[language] = table } }

    /// The contents of a `Localizable.strings` file
    public static func parse(_ data: Data) -> [String: String]? {
        (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: String]
    }

    public static func plural(_ count: Int, _ language: Language) -> Plural {
        let n = abs(count)
        switch language {
        case .english: return n == 1 ? .one : .other
        case .russian:
            if n % 10 == 1, n % 100 != 11 { return .one }
            if (2...4).contains(n % 10), !(12...14).contains(n % 100) { return .few }
            return .many
        }
    }

    static func text(_ key: String) -> String { box.read().1[key] ?? key }

    static func text(_ key: String, count: Int) -> String {
        let (language, table) = box.read()
        return form(of: key, count: count, language, in: table)
    }

    /// The form of `key` for `count` in a table: "key|one", "key|few", "key|many", else "key|other", else the key
    public static func form(of key: String, count: Int, _ language: Language, in table: [String: String]) -> String {
        table[key + "|" + plural(count, language).rawValue] ?? table[key + "|other"] ?? key
    }

    /// The forms a language needs for every counted text
    public static func forms(_ language: Language) -> [Plural] { language == .english ? [.one, .other] : [.one, .few, .many] }
}

/// The text in the language of the app. `%@` and `%lld` in the key take the arguments
public func tr(_ key: String) -> String { Strings.text(key) }

public func tr(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: Strings.text(key), arguments: arguments)
}

/// A text with a count in the right form: "1 item", "5 items"; «1 объект», «3 объекта», «5 объектов».
/// The key is the English text for many. The count fills the text unless `shown` is given (a count with separators)
public func trn(_ key: String, _ count: Int, shown: String? = nil) -> String {
    let format = Strings.text(key, count: count)
    if let shown { return String(format: format, shown) }
    return String(format: format, count)
}

/// The same with several values in the text: the count picks the form, `arguments` fill it in their order
public func trn(_ key: String, _ count: Int, _ arguments: [CVarArg]) -> String {
    String(format: Strings.text(key, count: count), arguments: arguments)
}
