import Testing
@testable import BubbleCore

@Suite("The app keeps itself small")
struct ResourcePolicyTests {
    private func inputs(_ change: (inout ResourcePolicy.Inputs) -> Void = { _ in }) -> ResourcePolicy.Inputs {
        var inputs = ResourcePolicy.Inputs()
        inputs.budget = 1000
        inputs.threads = 4
        change(&inputs)
        return inputs
    }

    @Test("memory against the limit: fine, near from 80%, over from 100%")
    func levels() {
        #expect(ResourcePolicy.level(footprint: 799, budget: 1000) == .fine)
        #expect(ResourcePolicy.level(footprint: 800, budget: 1000) == .near)
        #expect(ResourcePolicy.level(footprint: 999, budget: 1000) == .near)
        #expect(ResourcePolicy.level(footprint: 1000, budget: 1000) == .over)
        #expect(ResourcePolicy.level(footprint: 5, budget: 0) == .fine)
    }

    @Test("a quiet Mac: all the threads, the duplicate search runs, nothing to say")
    func quiet() {
        let plan = ResourcePolicy.plan(inputs())
        #expect(plan == ResourcePolicy.Plan(threads: 4, duplicates: true, shedsCaches: false, stopsWork: false, level: .fine, reason: nil))
    }

    @Test("near the limit: lists dropped, the search paused, half the threads; over it: the work stops")
    func memory() {
        let near = ResourcePolicy.plan(inputs { $0.footprint = 850 })
        #expect(near.threads == 2)
        #expect(!near.duplicates)
        #expect(near.shedsCaches)
        #expect(!near.stopsWork)
        #expect(near.reason == .memoryNear)
        let over = ResourcePolicy.plan(inputs { $0.footprint = 1200 })
        #expect(over.stopsWork)
        #expect(over.threads == 1)
        #expect(over.reason == .memoryOver)
    }

    @Test("what macOS says about the whole Mac: warning sheds and pauses, critical stops")
    func pressure() {
        let warning = ResourcePolicy.plan(inputs { $0.pressure = .warning })
        #expect(warning.shedsCaches)
        #expect(!warning.duplicates)
        #expect(!warning.stopsWork)
        #expect(warning.reason == .systemMemoryWarning)
        let critical = ResourcePolicy.plan(inputs { $0.pressure = .critical })
        #expect(critical.stopsWork)
        #expect(critical.reason == .systemMemoryCritical)
    }

    @Test("a hot, busy, saving or hidden Mac gets fewer threads, never fewer than one")
    func throttles() {
        #expect(ResourcePolicy.plan(inputs { $0.heat = .fair }).threads == 4)
        #expect(ResourcePolicy.plan(inputs { $0.heat = .serious }).threads == 2)
        #expect(ResourcePolicy.plan(inputs { $0.heat = .critical }).threads == 1)
        #expect(ResourcePolicy.plan(inputs { $0.othersBusy = 0.59 }).threads == 4)
        let busy = ResourcePolicy.plan(inputs { $0.othersBusy = 0.7 })
        #expect(busy.threads == 2)
        #expect(busy.reason == .busy)
        #expect(busy.duplicates)
        let saving = ResourcePolicy.plan(inputs { $0.lowPower = true })
        #expect(saving.threads == 2)
        #expect(saving.reason == .lowPower)
        let hidden = ResourcePolicy.plan(inputs { $0.visible = false })
        #expect(hidden.threads == 2)
        #expect(hidden.duplicates)
        #expect(hidden.reason == .hidden)
        #expect(ResourcePolicy.plan(inputs { $0.threads = 1; $0.lowPower = true; $0.visible = false }).threads == 1)
    }

    @Test("several reasons: the strictest plan, the most serious reason")
    func several() {
        let plan = ResourcePolicy.plan(inputs { $0.visible = false; $0.heat = .critical; $0.footprint = 900 })
        #expect(plan.threads == 1)
        #expect(plan.reason == .memoryNear)
        #expect(plan.shedsCaches)
    }

    @Test("half of the fast cores scan, between 2 and 8")
    func threads() {
        #expect(ResourcePolicy.defaultThreads(performanceCores: 1) == 2)
        #expect(ResourcePolicy.defaultThreads(performanceCores: 8) == 4)
        #expect(ResourcePolicy.defaultThreads(performanceCores: 10) == 5)
        #expect(ResourcePolicy.defaultThreads(performanceCores: 24) == 8)
        // a number from Settings: never above the fast cores
        #expect(ResourcePolicy.threads(chosen: 0, performanceCores: 8) == 4)
        #expect(ResourcePolicy.threads(chosen: 2, performanceCores: 8) == 2)
        #expect(ResourcePolicy.threads(chosen: 16, performanceCores: 8) == 8)
    }

    @Test("CPU percent the Activity Monitor way, and what the others take")
    func cpu() {
        #expect(ResourcePolicy.cpuPercent(cpuSeconds: 12, earlier: 10, wallSeconds: 1) == 200)
        #expect(ResourcePolicy.cpuPercent(cpuSeconds: 10, earlier: 10, wallSeconds: 1) == 0)
        #expect(ResourcePolicy.cpuPercent(cpuSeconds: 10, earlier: 12, wallSeconds: 1) == 0)
        #expect(ResourcePolicy.cpuPercent(cpuSeconds: 10, earlier: 9, wallSeconds: 0) == 0)
        #expect(abs(ResourcePolicy.othersBusy(busy: 0.8, ownPercent: 200, cores: 10) - 0.6) < 1e-9)
        #expect(ResourcePolicy.othersBusy(busy: 0.1, ownPercent: 400, cores: 10) == 0)
        // the number on screen: the average of the last three looks, so one busy second does not make it jump
        var samples: [Double] = []
        for sample in [10.0, 20, 300, 30] { samples = ResourcePolicy.recent(samples, adding: sample, keep: 3) }
        #expect(samples == [20, 300, 30])
        #expect(abs(ResourcePolicy.average(samples) - 116.666) < 0.01)
        #expect(ResourcePolicy.average([]) == 0)
    }

    @Test("leftovers of folders read again are tidied before they pass a quarter of the tree")
    func compaction() {
        #expect(!ResourcePolicy.compactionDue(nodes: 1_000_000, live: 1_000_000))
        #expect(!ResourcePolicy.compactionDue(nodes: 1_100_000, live: 1_000_000))
        #expect(ResourcePolicy.compactionDue(nodes: 1_100_001, live: 1_000_000))
        // a small tree: not after every little change
        #expect(!ResourcePolicy.compactionDue(nodes: 60_000, live: 10_000))
        #expect(ResourcePolicy.compactionDue(nodes: 60_001, live: 10_000))
    }

    @Test("a background reader rests three times as long as it worked to stay at a quarter of a core")
    func pause() {
        #expect(ResourcePolicy.pause(afterWork: 0.004, share: 0.25) == 0)
        #expect(abs(ResourcePolicy.pause(afterWork: 0.01, share: 0.25) - 0.03) < 1e-9)
        #expect(abs(ResourcePolicy.pause(afterWork: 0.1, share: 0.5) - 0.1) < 1e-9)
        #expect(ResourcePolicy.pause(afterWork: 5, share: 0.25) == 1)
        #expect(ResourcePolicy.pause(afterWork: 1, share: 1) == 0)
        #expect(ResourcePolicy.pause(afterWork: 1, share: 0) == 0)
    }

    @Test("a whole-disk scan never starts by itself unless there is no picture or the user allowed it (R27)")
    func overflow() {
        #expect(ChangePlan.overflow(hasPicture: true, automatic: false) == .keepAndTell)
        #expect(ChangePlan.overflow(hasPicture: true, automatic: true) == .scanAll)
        #expect(ChangePlan.overflow(hasPicture: false, automatic: false) == .scanAll)
        #expect(ChangePlan.overflow(hasPicture: false, automatic: true) == .scanAll)
    }
}
