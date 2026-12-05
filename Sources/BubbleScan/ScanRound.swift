/// The numbers of a round of rescans: several folders read one after another are one job for the user
public enum ScanRound {
    public static func sum(_ base: ScanEngine.Progress, _ step: ScanEngine.Progress) -> ScanEngine.Progress {
        var total = step
        total.entries += base.entries
        total.directories += base.directories
        total.bytes += base.bytes
        total.unreadable += base.unreadable
        total.sawSharedSpace = base.sawSharedSpace || step.sawSharedSpace
        return total
    }

    /// How far the job is, 0...1. A whole scan goes by bytes against what the disk reports as used; a round of
    /// folders by folders done. nil when nothing is known yet: the ring spins
    public static func fraction(scanned: Int64, expected: Int64, scoped: Bool, stepsDone: Int, stepsLeft: Int) -> Double? {
        if scoped {
            let total = stepsDone + stepsLeft + 1
            return total > 1 ? Double(stepsDone) / Double(total) : (expected > 0 ? min(Double(scanned) / Double(expected), 0.99) : nil)
        }
        guard expected > 0, scanned > 0 else { return nil }
        return min(Double(scanned) / Double(expected), 0.99)
    }
}
