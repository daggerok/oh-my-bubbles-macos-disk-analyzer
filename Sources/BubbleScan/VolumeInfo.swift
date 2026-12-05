import BubbleCore
import Darwin
import Foundation

/// Name, capacity and free space of a mounted volume. Needs no Full Disk Access, so the first bubble shows at once
public struct VolumeInfo: Sendable, Equatable {
    public let name: String
    public let total: Int64
    /// What Finder and System Settings call available: free now plus what macOS can purge on demand
    public let available: Int64
    /// Free right now, the number df shows
    public let freeNow: Int64
    public let uuid: String
    public var used: Int64 { max(total - available, 0) }
    public var purgeable: Int64 { max(available - freeNow, 0) }

    public init(name: String, total: Int64, available: Int64, freeNow: Int64? = nil, uuid: String = "") {
        self.name = name
        self.total = total
        self.available = available
        self.freeNow = freeNow ?? available
        self.uuid = uuid
    }

    /// The boot volume ("Macintosh HD")
    public static func boot() throws -> VolumeInfo {
        try of(URL(filePath: "/"))
    }

    public static func of(_ url: URL) throws -> VolumeInfo {
        let values = try url.resourceValues(forKeys: [
            .volumeLocalizedNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey, .volumeUUIDStringKey,
        ])
        let free = Int64(values.volumeAvailableCapacity ?? 0)
        return VolumeInfo(
            name: values.volumeLocalizedName ?? url.lastPathComponent,
            total: Int64(values.volumeTotalCapacity ?? 0),
            available: max(values.volumeAvailableCapacityForImportantUsage ?? 0, free),
            freeNow: free,
            uuid: values.volumeUUIDString ?? ""
        )
    }

    /// A mounted volume of the boot disk's APFS container and the bytes it uses itself
    public struct Sibling: Sendable, Equatable {
        public let mountPoint: String
        public let used: Int64
    }

    /// Every volume that shares the container with `/`: the sealed system volume, Data, VM, Preboot, Update.
    /// Their space is used space of "Macintosh HD" too, though no folder of the scan holds it
    public static func containerVolumes() -> [Sibling] {
        var list: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&list, MNT_NOWAIT)
        guard count > 0, let list else { return [] }
        defer { free(list) }
        func text<T>(_ tuple: T) -> String {
            withUnsafeBytes(of: tuple) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
        /// "/dev/disk3s1s1" -> "disk3"
        func container(_ device: String) -> String? {
            guard device.hasPrefix("/dev/disk") else { return nil }
            let digits = device.dropFirst("/dev/disk".count).prefix { $0.isNumber }
            return digits.isEmpty ? nil : "disk" + digits
        }
        let mounts = (0..<Int(count)).map { (text(list[$0].f_mntonname), text(list[$0].f_mntfromname)) }
        guard let boot = mounts.first(where: { $0.0 == "/" }).flatMap({ container($0.1) }) else { return [] }
        return mounts.compactMap { mount in
            guard container(mount.1) == boot, let used = spaceUsed(mountPoint: mount.0) else { return nil }
            return Sibling(mountPoint: mount.0, used: used)
        }
    }

    /// ATTR_VOL_SPACEUSED: bytes this one volume uses inside its container
    static func spaceUsed(mountPoint: String) -> Int64? {
        var list = attrlist()
        list.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        list.volattr = 0x8000_0000 | 0x0080_0000  // ATTR_VOL_INFO | ATTR_VOL_SPACEUSED
        var buffer = [UInt8](repeating: 0, count: 16)
        guard getattrlist(mountPoint, &list, &buffer, buffer.count, 0) == 0 else { return nil }
        return buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: Int64.self) }
    }
}
