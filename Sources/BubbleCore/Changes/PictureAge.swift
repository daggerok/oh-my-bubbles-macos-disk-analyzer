/// Whether the picture is still true. macOS may drop events at any moment, in the middle of a scan too: that is
/// remembered here until the round is over, and answered then. Pure: what happened in, what to do out
public struct PictureAge: Equatable, Sendable {
    /// Changes were missed and nothing has read them since: the status line says so
    public private(set) var isOld = false
    /// The same before the whole-disk scan that runs now: a scan that is stopped did not repair anything
    private var wasOld = false
    /// Events were dropped while something was being read, nobody has answered that yet
    private var dropped = false

    public init() {}

    public mutating func markOld() { isOld = true }

    /// Events were dropped. true: answer now; false: a round is running, `roundFinished` or `scanStopped` answers
    public mutating func eventsDropped(reading: Bool) -> Bool {
        if reading { dropped = true }
        return !reading
    }

    /// A whole-disk scan reads everything that was missed before it
    public mutating func wholeScanStarted() {
        wasOld = isOld || dropped
        isOld = false
        dropped = false
    }

    /// The scan ended early, by the user or for memory: nothing starts by itself, what was missed stays missed
    public mutating func scanStopped(wholeDisk: Bool) {
        if dropped || (wholeDisk && wasOld) { isOld = true }
        dropped = false
    }

    /// Everything queued has been read. true: events were dropped meanwhile, the picture needs an answer
    public mutating func roundFinished() -> Bool {
        defer { dropped = false }
        return dropped
    }
}
