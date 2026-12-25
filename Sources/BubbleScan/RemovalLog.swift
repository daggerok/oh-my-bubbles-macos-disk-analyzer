import BubbleCore
import Foundation

public enum RemovalMode: String, Sendable, Codable { case trash, permanent }

/// One line of the app's own removal log: what went where. The Trash itself gets no metadata (R11), undo reads this
public struct RemovalRecord: Codable, Sendable, Equatable {
    /// `purged`: deleted from the Trash for good from the Removed items list (owner request R28)
    public enum Kind: String, Codable, Sendable { case removed, undone, dryRun, purged }

    /// One removed thing across the lines of the log
    public var key: String { batch + "\n" + original }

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
    /// A permanent removal that stopped halfway: `size` is gone, the rest is still at `original`. Missing in older logs
    public var partial: Bool?
}

/// The removal log: one JSON object per line in `removals.jsonl`, readable only by the owner
public struct RemovalLog: Sendable {
    public let folder: String

    public init(folder: String) { self.folder = folder }

    /// ~/Library/Application Support/io.github.daggerok.ohmybubbles
    public static func standard() -> RemovalLog {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return RemovalLog(folder: base.appending(path: AppIdentity.bundleID).path(percentEncoded: false))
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

    /// The items of the newest removal to the Trash that was not put back yet. A removal with nothing left in the
    /// Trash, or with nothing `inside` the given folder, is passed over: it would hide the ones before it for good
    public func lastUndoable(inside root: String? = nil, exists: (String) -> Bool = RemovalLog.exists) -> [RemovalRecord] {
        let all = records()
        let settled = Set(all.filter { $0.kind == .undone || $0.kind == .purged }.map(\.key))
        guard let last = all.last(where: { record in
            record.kind == .removed && record.mode == .trash && !settled.contains(record.key)
                && root.map { record.original.hasPrefix($0 + "/") } ?? true && record.trash.map(exists) ?? false
        })
        else { return [] }
        return all.filter { $0.batch == last.batch && $0.kind == .removed && !settled.contains($0.key) }
    }

    /// Every removed thing with whether it came back. Item by item: putting one back says nothing about the others
    /// removed with it
    public func removals() -> [(path: String, undone: Bool)] {
        let all = records()
        let undone = Set(all.filter { $0.kind == .undone }.map(\.key))
        return all.filter { $0.kind == .removed }.map { ($0.original, undone.contains($0.key)) }
    }

    /// Everything the app ever removed, newest first, with where each thing is now. `exists` looks at a path
    public func removedItems(exists: (String) -> Bool = RemovalLog.exists) -> [RemovedItem] {
        let all = records()
        let putBack = Set(all.filter { $0.kind == .undone }.map(\.key))
        let purged = Set(all.filter { $0.kind == .purged }.map(\.key))
        return all.filter { $0.kind == .removed }.reversed().map { record in
            let place: RemovedItem.Place
            if putBack.contains(record.key) {
                place = .putBack
            } else if record.partial == true {
                place = .partlyDeleted
            } else if record.mode == .permanent || purged.contains(record.key) {
                place = .deleted
            } else if let trash = record.trash, exists(trash) {
                place = .inTrash
            } else {
                place = .gone
            }
            return RemovedItem(record: record, place: place)
        }
    }

    public static func exists(_ path: String) -> Bool {
        var status = stat()
        return lstat(path, &status) == 0
    }
}

/// A line of the Removed items list
public struct RemovedItem: Sendable, Equatable, Identifiable {
    public enum Place: Sendable, Equatable {
        /// Still where the app put it
        case inTrash
        /// Back at its place
        case putBack
        /// Deleted for good by this app: removed without the Trash, or deleted from the Trash in this list
        case deleted
        /// Deleting for good stopped halfway: the rest is still at its place
        case partlyDeleted
        /// Not in the Trash any more and not by this app: the Trash was emptied or the item was moved by hand
        case gone
    }

    public var record: RemovalRecord
    public var place: Place
    public var id: String { record.key }
    public var name: String { record.original.split(separator: "/").last.map(String.init) ?? record.original }
}
