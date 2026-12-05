import BubbleCore
import Foundation

public enum RemovalMode: String, Sendable, Codable { case trash, permanent }

/// One line of the app's own removal log: what went where. The Trash itself gets no metadata (R11), undo reads this
public struct RemovalRecord: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case removed, undone, dryRun }

    public var date: Date
    /// One id for everything removed by one confirmed dialog
    public var batch: String
    public var kind: Kind
    public var mode: RemovalMode
    public var original: String
    /// Where it lies in the Trash; nil for a permanent removal
    public var trash: String?
    public var size: Int64
    /// Folders the removal had to create inside the Trash, outermost first; undo takes away exactly these
    public var createdFolders: [String] = []
}

/// The removal log: one JSON object per line in `removals.jsonl`, readable only by the owner
public struct RemovalLog: Sendable {
    public let folder: String

    public init(folder: String) { self.folder = folder }

    /// ~/Library/Application Support/io.github.daggerok.ohmybubble
    public static func standard() -> RemovalLog {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return RemovalLog(folder: base.appending(path: "io.github.daggerok.ohmybubble").path(percentEncoded: false))
    }

    public var file: String { folder + "/removals.jsonl" }

    public func append(_ records: [RemovalRecord]) throws {
        guard !records.isEmpty else { return }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = Data()
        for record in records {
            data.append(try encoder.encode(record))
            data.append(0x0A)
        }
        let descriptor = open(file, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(descriptor) }
        let written = data.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
        guard written == data.count else { throw CocoaError(.fileWriteUnknown) }
    }

    public func records() -> [RemovalRecord] {
        guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return text.split(separator: "\n").compactMap { try? decoder.decode(RemovalRecord.self, from: Data($0.utf8)) }
    }

    /// The items of the newest removal to the Trash that was not put back yet
    public func lastUndoable() -> [RemovalRecord] {
        let all = records()
        let undone = Set(all.filter { $0.kind == .undone }.map(\.batch))
        guard let last = all.last(where: { $0.kind == .removed && $0.mode == .trash && !undone.contains($0.batch) })
        else { return [] }
        return all.filter { $0.batch == last.batch && $0.kind == .removed }
    }
}
