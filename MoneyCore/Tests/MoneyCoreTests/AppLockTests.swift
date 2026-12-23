import Testing
@testable import MoneyCore

@Suite struct AppLockTests {
    let start = ContinuousClock.now

    private func lock(_ delay: AppLock.Delay, away seconds: Int) -> AppLock {
        var lock = AppLock(isOn: true, delay: delay)
        lock.unlock()
        lock.leave(at: start)
        lock.comeBack(at: start + .seconds(seconds))
        return lock
    }

    @Test func openingTheAppAsksOnlyWhenTheLockIsOn() {
        #expect(AppLock(isOn: true, delay: .fiveMinutes).isLocked)
        #expect(!AppLock(isOn: false, delay: .rightAway).isLocked)
    }

    @Test func unlockingOpensIt() {
        var lock = AppLock(isOn: true)
        lock.unlock()
        #expect(!lock.isLocked)
        #expect(lock.isOn)
    }

    @Test(arguments: [(AppLock.Delay.rightAway, 0, true), (.minute, 59, false), (.minute, 60, true), (.fiveMinutes, 299, false), (.fiveMinutes, 300, true)])
    func locksAfterBeingAwayLongEnough(delay: AppLock.Delay, away: Int, isLocked: Bool) {
        #expect(lock(delay, away: away).isLocked == isLocked)
    }

    /// So the picture iOS takes for the app switcher, and a keyboard left open, belong to the lock screen.
    @Test func rightAwayLocksWhileLeaving() {
        var lock = AppLock(isOn: true, delay: .rightAway)
        lock.unlock()
        lock.leave(at: start)
        #expect(lock.isLocked)
    }

    @Test func offNeverLocks() {
        var lock = AppLock()
        lock.leave(at: start)
        lock.comeBack(at: start + .seconds(10_000))
        #expect(!lock.isLocked)
    }

    @Test func leavingAgainWithoutComingBackKeepsTheFirstTime() {
        var lock = AppLock(isOn: true, delay: .minute)
        lock.unlock()
        lock.leave(at: start)
        lock.leave(at: start + .seconds(50))
        lock.comeBack(at: start + .seconds(70))
        #expect(lock.isLocked)
    }

    @Test func comingBackInTimeStartsOver() {
        var lock = lock(.minute, away: 30)
        lock.comeBack(at: start + .seconds(500))
        #expect(!lock.isLocked)
        lock.leave(at: start + .seconds(500))
        lock.comeBack(at: start + .seconds(550))
        #expect(!lock.isLocked)
    }

    @Test func aLockedAppStaysLockedHoweverShortTheBreak() {
        var lock = lock(.minute, away: 60)
        lock.leave(at: start + .seconds(61))
        lock.comeBack(at: start + .seconds(62))
        #expect(lock.isLocked)
    }

    @Test func turningItOnLocksOnlyAfterLeaving() {
        var lock = AppLock()
        lock.turn(on: true)
        #expect(lock.isOn)
        #expect(!lock.isLocked)
        lock.leave(at: start)
        #expect(lock.isLocked)
    }

    @Test func turningItOffNeedsAnUnlockedApp() {
        var lock = AppLock(isOn: true)
        lock.turn(on: false)
        #expect(lock.isOn)
        #expect(lock.isLocked)
        lock.unlock()
        lock.turn(on: false)
        #expect(!lock.isOn)
    }

    /// Everything stays visible only while the app is in use and unlocked.
    @Test func hidesWhenLockedOrNotInUse() {
        var lock = AppLock(isOn: true, delay: .minute)
        #expect(lock.hides(isInUse: true))
        lock.unlock()
        #expect(!lock.hides(isInUse: true))
        #expect(lock.hides(isInUse: false))
        #expect(!AppLock().hides(isInUse: false))
    }
}
