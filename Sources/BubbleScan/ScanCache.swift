import BubbleCore
import Foundation

/// The last scan on disk, so the next launch shows bubbles at once. One LZFSE file per volume, readable by the
/// owner only: it lists every file name of the disk
public struct ScanCache: Sendable {
    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    /// ~/Library/Caches/<bundle id>
    public static func standard(bundleID: String = "io.github.daggerok.ohmybubble") -> ScanCache {
        ScanCache(folder: URL.cachesDirectory.appending(path: bundleID, directoryHint: .isDirectory))
    }

    public func file(volumeUUID: String) -> URL {
        folder.appending(path: "scan-\(volumeUUID.isEmpty ? "folder" : volumeUUID).bin")
    }

    public func save(_ tree: FileTree) throws {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let packed = try (tree.encoded() as NSData).compressed(using: .lzfse) as Data
        let target = file(volumeUUID: tree.volumeUUID)
        try packed.write(to: target, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path(percentEncoded: false))
    }

    /// nil when there is no cache, it is damaged, of another format version or of another root
    public func load(volumeUUID: String, rootPath: String) -> FileTree? {
        guard let packed = try? Data(contentsOf: file(volumeUUID: volumeUUID)),
            let raw = try? (packed as NSData).decompressed(using: .lzfse) as Data,
            let tree = FileTree(decoding: raw),
            tree.volumeUUID == volumeUUID, tree.rootPath == rootPath, tree.scannedAt != 0
        else { return nil }
        return tree
    }

    public func clear() {
        try? FileManager.default.removeItem(at: folder)
    }
}
