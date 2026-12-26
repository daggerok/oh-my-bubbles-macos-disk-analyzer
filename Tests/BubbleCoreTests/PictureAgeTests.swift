import Testing

@testable import BubbleCore

@Suite("Is the picture still true")
struct PictureAgeTests {
    @Test("events dropped while nothing is read are answered at once")
    func idle() {
        var age = PictureAge()
        let answer1 = age.eventsDropped(reading: false)
        #expect(answer1)
        let answer2 = age.roundFinished()
        #expect(!answer2)
    }

    @Test("events dropped in the middle of a scan are answered when it is over, once")
    func whileReading() {
        var age = PictureAge()
        let answer3 = age.eventsDropped(reading: true)
        #expect(!answer3)
        #expect(!age.isOld)
        let answer4 = age.roundFinished()
        #expect(answer4)
        let answer5 = age.roundFinished()
        #expect(!answer5)
    }

    @Test("a whole-disk scan covers what was dropped before it, not what is dropped during it")
    func wholeScan() {
        var age = PictureAge()
        age.markOld()
        _ = age.eventsDropped(reading: true)
        age.wholeScanStarted()
        #expect(!age.isOld)
        let answer6 = age.roundFinished()
        #expect(!answer6)
        age.wholeScanStarted()
        _ = age.eventsDropped(reading: true)
        let answer7 = age.roundFinished()
        #expect(answer7)
    }

    @Test("a stopped scan leaves the picture as old as it was, and old when events were dropped")
    func stopped() {
        var old = PictureAge()
        old.markOld()
        old.wholeScanStarted()
        old.scanStopped(wholeDisk: true)
        #expect(old.isOld)

        var waiting = PictureAge()
        _ = waiting.eventsDropped(reading: true)
        waiting.wholeScanStarted()
        waiting.scanStopped(wholeDisk: true)
        #expect(waiting.isOld)

        var dropped = PictureAge()
        _ = dropped.eventsDropped(reading: true)
        dropped.scanStopped(wholeDisk: false)
        #expect(dropped.isOld)
        let answer8 = dropped.roundFinished()
        #expect(!answer8)

        var fresh = PictureAge()
        fresh.wholeScanStarted()
        fresh.scanStopped(wholeDisk: true)
        #expect(!fresh.isOld)
    }

    @Test("a folder read after a finished whole-disk scan and stopped does not make the picture old again")
    func stoppedFolder() {
        var age = PictureAge()
        age.markOld()
        age.wholeScanStarted()
        let answer9 = age.roundFinished()
        #expect(!answer9)
        age.scanStopped(wholeDisk: false)
        #expect(!age.isOld)
    }

    @Test("a disk that is always busy is not read whole again and again")
    func noCircle() {
        let pause = ChangePlan.wholeScanPause
        #expect(ChangePlan.overflow(hasPicture: true, automatic: true, sinceWholeScan: 0) == .keepAndTell)
        #expect(ChangePlan.overflow(hasPicture: true, automatic: true, sinceWholeScan: pause - 1) == .keepAndTell)
        #expect(ChangePlan.overflow(hasPicture: true, automatic: true, sinceWholeScan: pause) == .scanAll)
        #expect(ChangePlan.overflow(hasPicture: true, automatic: true, sinceWholeScan: nil) == .scanAll)
        #expect(ChangePlan.overflow(hasPicture: true, automatic: false, sinceWholeScan: pause) == .keepAndTell)
        #expect(ChangePlan.overflow(hasPicture: false, automatic: false, sinceWholeScan: 0) == .scanAll)
    }
}
