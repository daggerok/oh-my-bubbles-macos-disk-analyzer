/// Sizes in decimal units, the way Finder and System Settings show them (1 GB = 1 000 000 000 bytes)
public enum ByteFormat {
    private static let units = [tr("KB"), tr("MB"), tr("GB"), tr("TB"), tr("PB")]

    /// "0 bytes", "999 bytes", "1 KB", "12.3 MB", "519.5 GB": one decimal below 100, none from 100 up
    public static func string(_ bytes: Int64) -> String {
        if bytes < 1000 { return tr("%lld bytes", max(bytes, 0)) }
        var value = Double(bytes)
        var unit = 0
        while value >= 999.95, unit < units.count {
            value /= 1000
            unit += 1
        }
        let rounded = value >= 100 ? value.rounded() : (value * 10).rounded() / 10
        let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
        return "\(text) \(units[unit - 1])"
    }

    /// Share of `part` in `whole` as 0...1, 0 when `whole` is not positive
    public static func fraction(_ part: Int64, of whole: Int64) -> Double {
        guard whole > 0 else { return 0 }
        return min(max(Double(part) / Double(whole), 0), 1)
    }
}
