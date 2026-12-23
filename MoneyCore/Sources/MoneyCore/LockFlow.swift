/// The lock while the app is opened, used, left and opened again. Whether it is really the owner is asked for with an effect.
public struct LockFlow: StateMachine, Hashable, Sendable {
    public enum Purpose: Hashable, Sendable { case unlock, turn(on: Bool) }

    public enum Question: Hashable, Sendable {
        case none
        /// Every question has its own number, so an old answer never counts for a new one.
        case asking(Purpose, number: Int)
    }

    public private(set) var lock = AppLock()
    public private(set) var question = Question.none
    /// Why the last try failed. Nil when it was only cancelled.
    public private(set) var problem: String?
    private var isInUse = false
    /// Asks by itself once after opening the app. More often would never let go of someone who cancels.
    private var asksWhenInUse = false
    private var count = 0

    public init() {}

    public var isAsking: Bool { question != .none }

    /// Whether to cover the app. The question itself also takes the app out of use.
    public var hides: Bool { lock.hides(isInUse: isInUse || isAsking) }

    public enum Event: Hashable, Sendable {
        /// The app was opened, with the settings it had.
        case connected(isOn: Bool, AppLock.Delay)
        case cameBack(ContinuousClock.Instant), started, paused, left(ContinuousClock.Instant)
        case unlockTapped, switched(on: Bool), delayChosen(AppLock.Delay)
        case confirmed(number: Int), refused(number: Int, problem: String?)
    }

    public enum Effect: Hashable, Sendable {
        case ask(Purpose, number: Int)
        /// Takes the question off the screen.
        case withdraw
    }

    public mutating func take(_ event: Event) -> Effect? {
        switch event {
        case .connected(let isOn, let delay):
            lock = AppLock(isOn: isOn, delay: delay)
            asksWhenInUse = true
        case .cameBack(let time):
            lock.comeBack(at: time)
            asksWhenInUse = true
        case .started:
            isInUse = true
            guard asksWhenInUse else { return nil }
            asksWhenInUse = false
            return ask(.unlock)
        case .paused: isInUse = false
        case .left(let time):
            lock.leave(at: time)
            isInUse = false
            guard isAsking else { return nil }
            // Someone else could have the phone when the answer comes.
            question = .none
            return .withdraw
        case .unlockTapped: return ask(.unlock)
        // Asks first. Turning it on then shows that unlocking works, and nobody else can turn it off.
        case .switched(let on): return ask(.turn(on: on))
        case .delayChosen(let delay): lock.delay = delay
        case .confirmed(let number):
            guard case .asking(let purpose, number) = question else { return nil }
            question = .none
            switch purpose {
            case .unlock: lock.unlock()
            case .turn(let on): lock.turn(on: on)
            }
        case .refused(let number, let problem):
            guard case .asking(_, number) = question else { return nil }
            (question, self.problem) = (.none, problem)
        }
        return nil
    }

    private mutating func ask(_ purpose: Purpose) -> Effect? {
        guard !isAsking, purpose != .unlock || lock.isLocked else { return nil }
        count += 1
        (question, problem) = (.asking(purpose, number: count), nil)
        return .ask(purpose, number: count)
    }
}
