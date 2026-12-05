import Foundation

/// Name, capacity and free space of a mounted volume. Needs no Full Disk Access, so the first bubble shows at once
public struct VolumeInfo: Sendable, Equatable {
    public let name: String
    public let total: Int64
    public let available: Int64
    public var used: Int64 { max(total - available, 0) }

    public init(name: String, total: Int64, available: Int64) {
        self.name = name
        self.total = total
        self.available = available
    }

    /// The boot volume ("Macintosh HD"). Available includes purgeable space, as System Settings counts it
    public static func boot() throws -> VolumeInfo {
        try of(URL(filePath: "/"))
    }

    public static func of(_ url: URL) throws -> VolumeInfo {
        let values = try url.resourceValues(forKeys: [
            .volumeLocalizedNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ])
        return VolumeInfo(
            name: values.volumeLocalizedName ?? url.lastPathComponent,
            total: Int64(values.volumeTotalCapacity ?? 0),
            available: values.volumeAvailableCapacityForImportantUsage ?? 0
        )
    }
}
