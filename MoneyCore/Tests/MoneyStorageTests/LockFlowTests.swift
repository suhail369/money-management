import Foundation
import MoneyCore
import Testing

/// The lock without Face ID. `AppLockTests` has the rules for when it locks.
@Suite struct LockFlowTests {
    let start = ContinuousClock.now

    /// The app was just opened, and is in use.
    func opened(isOn: Bool = true, _ delay: AppLock.Delay = .rightAway) -> (LockFlow, LockFlow.Effect?) {
        var flow = LockFlow()
        _ = flow.take(.connected(isOn: isOn, delay))
        #expect(flow.hides == isOn)
        let effect = flow.take(.started)
        return (flow, effect)
    }

    @Test func openingTheAppAsksOnce() {
        var (flow, effect) = opened()
        #expect(effect == .ask(.unlock, number: 1) && flow.isAsking && flow.hides)
        // The question itself takes the app out of use for a moment.
        #expect(flow.take(.paused) == nil && flow.take(.refused(number: 1, problem: nil)) == nil && flow.take(.started) == nil)
        #expect(!flow.isAsking && flow.hides && flow.problem == nil)
        #expect(flow.take(.unlockTapped) == .ask(.unlock, number: 2))
        #expect(flow.take(.confirmed(number: 2)) == nil)
        #expect(!flow.hides && !flow.lock.isLocked)
        #expect(flow.take(.unlockTapped) == nil)
    }

    @Test func withoutTheLockNothingIsAsked() {
        let (flow, effect) = opened(isOn: false)
        #expect(effect == nil && !flow.hides)
    }

    /// Someone else could have picked up the phone since.
    @Test func anAnswerAfterLeavingDoesNotCount() {
        var (flow, _) = opened()
        #expect(flow.take(.left(start)) == .withdraw)
        #expect(flow.take(.confirmed(number: 1)) == nil && flow.lock.isLocked)
        _ = flow.take(.cameBack(start + .seconds(5)))
        #expect(flow.take(.started) == .ask(.unlock, number: 2))
        #expect(flow.take(.confirmed(number: 1)) == nil && flow.lock.isLocked && flow.isAsking)
        #expect(flow.take(.confirmed(number: 2)) == nil && !flow.lock.isLocked)
    }

    @Test func aFailedTrySaysWhyUntilTheNext() {
        var (flow, _) = opened()
        _ = flow.take(.refused(number: 1, problem: "That didn't work."))
        #expect(flow.problem == "That didn't work." && flow.lock.isLocked)
        _ = flow.take(.unlockTapped)
        #expect(flow.problem == nil)
    }

    @Test(arguments: [true, false]) func turningItOnOrOffAsksFirst(on: Bool) {
        var (flow, _) = opened(isOn: !on)
        _ = flow.take(.confirmed(number: 1))
        guard case .ask(.turn(on: on), let number) = flow.take(.switched(on: on)) else { return #expect(Bool(false)) }
        #expect(flow.lock.isOn == !on)
        #expect(flow.take(.switched(on: on)) == nil)
        _ = flow.take(.confirmed(number: number))
        #expect(flow.lock.isOn == on && !flow.lock.isLocked)
    }

    /// Whatever is tapped, and however late Face ID answers.
    @Test(arguments: 1...300 as ClosedRange<UInt64>) func onlyTheRightAnswerOpensIt(seed: UInt64) {
        var world = FlowWorld(LockFlow(), seed: seed), time = start
        world.send(.connected(isOn: true, AppLock.Delay.allCases[Int(seed % 3)]))
        world.live(80, taps: {
            time += .seconds(20)
            return [.cameBack(time), .started, .started, .paused, .left(time), .unlockTapped, .switched(on: true), .switched(on: false), .delayChosen(.minute)]
        }()) { effect in
            switch effect {
            case .ask(_, let number): [.confirmed(number: number), .refused(number: number, problem: nil), .refused(number: number, problem: "No")]
            case .withdraw: [.paused]
            }
        } check: { before, event, world in
            var isRightAnswer = false
            if case .confirmed(let number) = event, case .asking(_, number: number) = before.question { isRightAnswer = true }
            if before.lock.isLocked, !world.flow.lock.isLocked { #expect(isRightAnswer) }
            if before.lock.isOn != world.flow.lock.isOn { #expect(isRightAnswer) }
            if case .left = event { #expect(!world.flow.isAsking && (!world.flow.lock.isOn || world.flow.hides)) }
        }
    }
}
