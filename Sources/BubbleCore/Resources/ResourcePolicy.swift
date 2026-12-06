/// How the app keeps itself small: what it may take, and what it gives up when it takes too much or the Mac has
/// other things to do. Pure rules; the numbers come from `ProcessUsage` and the system, the app acts on the plan
public enum ResourcePolicy {
    /// Memory of the app against its own limit
    public enum MemoryLevel: Int, Sendable, Comparable {
        case fine, near, over
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    /// What macOS says about the memory of the whole Mac
    public enum Pressure: Int, Sendable { case normal, warning, critical }

    /// How hot the Mac is (ProcessInfo.thermalState)
    public enum Heat: Int, Sendable { case nominal, fair, serious, critical }

    /// Why the app holds back, the most serious one; the status line says it in plain words
    public enum Reason: Sendable, Equatable {
        case memoryOver, systemMemoryCritical, memoryNear, systemMemoryWarning, hot, busy, lowPower, hidden
    }

    public struct Inputs: Sendable, Equatable {
        /// phys_footprint of the app, bytes
        public var footprint: Int64 = 0
        /// The limit the app set for itself, bytes
        public var budget: Int64 = ResourcePolicy.defaultBudget
        public var pressure = Pressure.normal
        public var heat = Heat.nominal
        public var lowPower = false
        /// A window of the app can be seen
        public var visible = true
        /// Share of all cores other programs keep busy, 0...1
        public var othersBusy = 0.0
        /// The threads a scan would use on a quiet Mac
        public var threads = 4
        public init() {}
    }

    public struct Plan: Sendable, Equatable {
        /// Scanner threads allowed right now, at least 1
        public var threads: Int
        /// The duplicate search may run
        public var duplicates: Bool
        /// Lists that can be made again are dropped
        public var shedsCaches: Bool
        /// The scan and the search are stopped: going on would hurt the Mac
        public var stopsWork: Bool
        public var level: MemoryLevel
        public var reason: Reason?
    }

    /// 1.5 GB: a scan of 8 million files peaks near 0.4 GB, and while a disk is read again the old picture stays on
    /// screen, so two trees live side by side; the rest is room for tidying one of them (docs/benchmarks.md, 4)
    public static let defaultBudget: Int64 = 1_500_000_000
    public static let budgets: [Int64] = [1_000_000_000, 1_500_000_000, 2_000_000_000, 3_000_000_000, 4_000_000_000]
    /// From this share of the limit the app starts to give things up
    public static let nearShare = 0.8

    public static func level(footprint: Int64, budget: Int64) -> MemoryLevel {
        guard budget > 0 else { return .fine }
        if footprint >= budget { return .over }
        return Double(footprint) >= Double(budget) * nearShare ? .near : .fine
    }

    /// Scanner threads on a quiet Mac: half of the fast cores, 2 to 8. The rest stays for everything else
    public static func defaultThreads(performanceCores: Int) -> Int { min(max(performanceCores / 2, 2), 8) }

    /// A number picked in Settings never goes above the fast cores of the Mac
    public static func threads(chosen: Int, performanceCores: Int) -> Int {
        chosen > 0 ? min(chosen, max(performanceCores, 2)) : defaultThreads(performanceCores: performanceCores)
    }

    public static func plan(_ inputs: Inputs) -> Plan {
        let level = level(footprint: inputs.footprint, budget: inputs.budget)
        let base = max(inputs.threads, 1)
        var plan = Plan(threads: base, duplicates: true, shedsCaches: false, stopsWork: false, level: level, reason: nil)
        // each reason only ever takes away; the first one named is the one the user reads
        func hold(_ reason: Reason, threads: Int, duplicates: Bool = true, sheds: Bool = false, stops: Bool = false) {
            plan.threads = min(plan.threads, max(threads, 1))
            plan.duplicates = plan.duplicates && duplicates
            plan.shedsCaches = plan.shedsCaches || sheds
            plan.stopsWork = plan.stopsWork || stops
            if plan.reason == nil { plan.reason = reason }
        }
        if level == .over { hold(.memoryOver, threads: 1, duplicates: false, sheds: true, stops: true) }
        if inputs.pressure == .critical { hold(.systemMemoryCritical, threads: 1, duplicates: false, sheds: true, stops: true) }
        if level == .near { hold(.memoryNear, threads: base / 2, duplicates: false, sheds: true) }
        if inputs.pressure == .warning { hold(.systemMemoryWarning, threads: base / 2, duplicates: false, sheds: true) }
        if inputs.heat == .critical { hold(.hot, threads: 1, duplicates: false) }
        if inputs.heat == .serious { hold(.hot, threads: base / 2, duplicates: false) }
        // the duplicate search is one throttled reader at a quarter of a core: a busy Mac or a window in the
        // background is no reason to stop it (and stopping it there made it start over again and again)
        if inputs.othersBusy >= 0.6 { hold(.busy, threads: base / 2) }
        if inputs.lowPower { hold(.lowPower, threads: base / 2, duplicates: false) }
        if !inputs.visible { hold(.hidden, threads: base / 2) }
        return plan
    }

    /// A folder read again is added at the end of the tree and its old records stay behind (`FileTree.graft`).
    /// On a disk that changes all the time that would grow without end: once the leftovers pass a tenth of the
    /// tree (and 50 000 records) the tree is tidied before it is shown. A quarter let a home folder of 7.7 million
    /// records swing between 460 and 720 MB while idle (1.3.3, see docs/benchmarks.md)
    public static func compactionDue(nodes: Int, live: Int) -> Bool { nodes > live + max(live / 10, 50_000) }

    /// CPU of the app as Activity Monitor shows it: 100 is one core kept busy
    public static func cpuPercent(cpuSeconds: Double, earlier: Double, wallSeconds: Double) -> Double {
        guard wallSeconds > 0, cpuSeconds >= earlier else { return 0 }
        return (cpuSeconds - earlier) / wallSeconds * 100
    }

    /// How long a background thread sleeps after `work` seconds of processor time to stay at `share` of one core.
    /// Less than 5 ms of work is not worth a sleep yet (0: go on and ask again); never more than a second at once
    public static func pause(afterWork work: Double, share: Double) -> Double {
        guard share > 0, share < 1, work >= 0.005 else { return 0 }
        return min(work * (1 / share - 1), 1)
    }

    /// The last `keep` samples with the new one at the end
    public static func recent(_ samples: [Double], adding sample: Double, keep: Int) -> [Double] {
        Array((samples + [sample]).suffix(max(keep, 1)))
    }

    public static func average(_ samples: [Double]) -> Double {
        samples.isEmpty ? 0 : samples.reduce(0, +) / Double(samples.count)
    }

    /// Share of all cores busy with other programs: `busy` is the share of all cores in use, `own` the app's percent
    public static func othersBusy(busy: Double, ownPercent: Double, cores: Int) -> Double {
        guard cores > 0 else { return 0 }
        return min(max(busy - ownPercent / 100 / Double(cores), 0), 1)
    }
}
