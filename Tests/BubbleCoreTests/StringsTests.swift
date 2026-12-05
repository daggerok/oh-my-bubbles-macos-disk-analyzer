import Foundation
import Testing
@testable import BubbleCore

@Suite("Strings")
struct StringsTests {
    /// Every `tr("...")` key of the sources, with the file it was seen in
    private func keys() throws -> [String: String] {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources")
        let pattern = try NSRegularExpression(pattern: #"\btr\(\s*"((?:[^"\\]|\\.)*)""#)
        var found: [String: String] = [:]
        let walker = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        while let file = walker?.nextObject() as? URL {
            guard file.pathExtension == "swift", !file.lastPathComponent.hasPrefix("Strings") else { continue }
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

    @Test("every text of the app has a Russian line")
    func complete() throws {
        let used = try keys()
        #expect(used.count > 50)
        for (key, file) in used.sorted(by: { $0.key < $1.key }) {
            #expect(Strings.ru[key] != nil, "no Russian for \"\(key)\" (\(file))")
        }
    }

    @Test("no Russian line is left without a use")
    func noLeftovers() throws {
        let used = try keys()
        for key in Strings.ru.keys.sorted() { #expect(used[key] != nil, "unused: \"\(key)\"") }
    }

    @Test("a translation takes the same values in the same order")
    func sameSlots() {
        for (key, value) in Strings.ru {
            #expect(slots(key) == slots(value), "\"\(key)\"")
            #expect(!value.isEmpty)
        }
    }

    @Test("English is the key itself")
    func english() {
        #expect(Strings.text("Scan", russian: false) == "Scan")
        #expect(Strings.text("no such key", russian: true) == "no such key")
    }
}
