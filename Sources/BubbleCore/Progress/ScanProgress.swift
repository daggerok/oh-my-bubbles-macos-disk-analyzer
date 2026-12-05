/// What the user is told while a scan runs (owner requirement R12: the user should know what is happening)
public struct ScanProgress: Sendable, Equatable {
    /// 0...100, nil when the size of what is scanned is not known up front (a single folder)
    public let percent: Int?
    /// True when the percent cannot be exact: clones and hard links are counted once, folders may be unreadable
    /// or skipped, and the volume holds space no folder accounts for
    public let isApproximate: Bool

    /// - scanned: bytes on disk counted so far
    /// - expected: used bytes of the volume, known before the scan starts; 0 or less when unknown
    /// A running scan never shows 100: it stops at 99 until it is really done
    public init(scanned: Int64, expected: Int64, finished: Bool, sharedSpace: Bool = false, unreadable: Int = 0, limited: Bool = false) {
        isApproximate = sharedSpace || unreadable > 0 || limited
        if finished {
            percent = 100
        } else if expected <= 0 {
            percent = nil
        } else {
            let raw = Double(max(scanned, 0)) / Double(expected) * 100
            percent = min(max(Int(raw), 0), 99)
        }
    }

    /// "about 62%", "62%", "" when the percent is unknown
    public var text: String {
        guard let percent else { return "" }
        return isApproximate && percent < 100 ? tr("about %@", "\(percent)%") : "\(percent)%"
    }

    /// "14 s", "2 min 05 s"
    public static func elapsed(_ seconds: Double) -> String {
        let whole = max(Int(seconds), 0)
        if whole < 60 { return tr("%lld s", whole) }
        let rest = whole % 60
        return tr("%lld min %@ s", whole / 60, (rest < 10 ? "0" : "") + String(rest))
    }
}

/// Lets something happen at most once per `interval` seconds: the status line updates 10 times a second at most,
/// the picture 4 times, however often the timer or the scanner asks
public struct RateLimiter: Sendable {
    public let interval: Double
    private var last: Double?

    public init(interval: Double) { self.interval = interval }

    /// True when enough time passed since the last time this returned true
    public mutating func allows(at time: Double) -> Bool {
        if let last, time - last < interval { return false }
        last = time
        return true
    }

    public mutating func reset() { last = nil }
}
