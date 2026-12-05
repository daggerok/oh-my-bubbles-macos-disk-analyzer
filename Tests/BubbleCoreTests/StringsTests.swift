import Foundation
import Testing
@testable import BubbleCore

@Suite("Strings")
struct StringsTests {
    private static let repo = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func table(_ language: Strings.Language) throws -> [String: String] {
        let file = Self.repo.appending(path: "Resources/\(language.code).lproj/Localizable.strings")
        return try #require(Strings.parse(try Data(contentsOf: file)))
    }

    /// Every `tr("...")` (plain) and `trn("...")` (counted) key of the sources, with the file it was seen in
    private func keys(counted: Bool) throws -> [String: String] {
        let pattern = try NSRegularExpression(pattern: #"\b"# + (counted ? "trn" : "tr") + #"\(\s*"((?:[^"\\]|\\.)*)""#)
        var found: [String: String] = [:]
        let walker = FileManager.default.enumerator(at: Self.repo.appending(path: "Sources"), includingPropertiesForKeys: nil)
        while let file = walker?.nextObject() as? URL {
            guard file.pathExtension == "swift", file.lastPathComponent != "Strings.swift" else { continue }
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text) else { continue }
                // the key as the program sees it: \" is a quote, \\ a backslash
                let key = String(text[range]).replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
                found[key] = file.lastPathComponent
            }
        }
        return found
    }

    private func slots(_ text: String) -> [String] {
        let pattern = try! NSRegularExpression(pattern: "%(@|lld|d|\\.[0-9]f)")
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { String(text[Range($0.range, in: text)!]) }
    }

    /// The keys a table must hold: plain ones as they are, counted ones once per form of the language
    private func wanted(_ language: Strings.Language) throws -> [String: String] {
        var result = try keys(counted: false)
        for (key, file) in try keys(counted: true) {
            for form in Strings.forms(language) { result[key + "|" + form.rawValue] = file }
        }
        return result
    }

    @Test("every text of the app is in both tables", arguments: Strings.Language.allCases)
    func complete(language: Strings.Language) throws {
        let table = try table(language)
        let wanted = try wanted(language)
        #expect(wanted.count > 200)
        for (key, file) in wanted.sorted(by: { $0.key < $1.key }) {
            #expect(table[key] != nil, "no \(language.code) line for \"\(key)\" (\(file))")
        }
    }

    @Test("no line is left without a use", arguments: Strings.Language.allCases)
    func noLeftovers(language: Strings.Language) throws {
        let wanted = try wanted(language)
        for key in try table(language).keys.sorted() { #expect(wanted[key] != nil, "unused in \(language.code): \"\(key)\"") }
    }

    @Test("a line takes the same values in the same order as its key", arguments: Strings.Language.allCases)
    func sameSlots(language: Strings.Language) throws {
        for (key, value) in try table(language) {
            let plain = key.split(separator: "|").first.map(String.init) ?? key
            #expect(slots(key.contains("|") ? plain : key) == slots(value), "\(language.code): \"\(key)\"")
            #expect(!value.isEmpty)
        }
    }

    @Test("English lines are the keys themselves")
    func english() throws {
        for (key, value) in try table(.english) where !key.contains("|") { #expect(key == value) }
    }

    @Test("Russian counts: 1 объект, 2 объекта, 5 объектов, 11 объектов, 21 объект, 112 объектов")
    func russianCounts() throws {
        let table = try table(.russian)
        let expected = [0: "объектов", 1: "объект", 2: "объекта", 4: "объекта", 5: "объектов", 11: "объектов", 12: "объектов", 14: "объектов",
                        21: "объект", 22: "объекта", 25: "объектов", 101: "объект", 111: "объектов", 112: "объектов", 1004: "объекта"]
        for (count, word) in expected {
            let text = String(format: Strings.form(of: "%lld items", count: count, .russian, in: table), count)
            #expect(text == "\(count) \(word)")
        }
    }

    @Test("English counts: 1 item, 0 and 2 items")
    func englishCounts() throws {
        let table = try table(.english)
        #expect(Strings.form(of: "%lld items", count: 1, .english, in: table) == "%lld item")
        #expect(Strings.form(of: "%lld items", count: 0, .english, in: table) == "%lld items")
        #expect(Strings.form(of: "%lld items", count: 2, .english, in: table) == "%lld items")
        // no table (the bare binary of a test): the key itself
        #expect(Strings.form(of: "%lld items", count: 1, .english, in: [:]) == "%lld items")
    }
}
