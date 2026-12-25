import Foundation

/// A throwaway folder under .build/test-fixtures of this repo (APFS, gitignored), found from this file's own path.
/// Never the system temp folder, never anything outside the repo
struct Fixture {
    let root: URL

    init(file: String = #filePath) throws {
        let repo = URL(filePath: file).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        root = repo.appending(path: ".build/test-fixtures/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// The files of a test volume that is mounted already. It is detached, never `remove`d
    init(volume: String) { root = URL(filePath: volume, directoryHint: .isDirectory) }

    var path: String { root.path(percentEncoded: false).trimmingSuffix("/") }

    func url(_ relative: String) -> URL { root.appending(path: relative) }

    @discardableResult
    func folder(_ relative: String) throws -> URL {
        let target = url(relative)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        return target
    }

    /// A file of `bytes` real bytes (random, so APFS cannot compress them away)
    @discardableResult
    func write(_ relative: String, bytes: Int) throws -> URL {
        let target = url(relative)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        var generator = SystemRandomNumberGenerator()
        var data = Data(count: bytes)
        data.withUnsafeMutableBytes { buffer in
            for index in stride(from: 0, to: bytes - 7, by: 8) {
                buffer.storeBytes(of: generator.next(), toByteOffset: index, as: UInt64.self)
            }
        }
        try data.write(to: target)
        return target
    }

    func remove() {
        // restore access first, a test may have closed a folder
        if let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) {
            for case let item as URL in walker { chmod(item.path(percentEncoded: false), 0o700) }
        }
        try? FileManager.default.removeItem(at: root)
    }
}

extension String {
    func trimmingSuffix(_ suffix: String) -> String {
        count > 1 && hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
