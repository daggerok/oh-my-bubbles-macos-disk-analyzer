import os

/// A value behind an unfair lock. The scanner threads and the UI meet only here
public final class Locked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock: os_unfair_lock_t

    public init(_ value: Value) {
        self.value = value
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
    }

    deinit {
        lock.deinitialize(count: 1)
        lock.deallocate()
    }

    public func withLock<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        return try body(&value)
    }
}
