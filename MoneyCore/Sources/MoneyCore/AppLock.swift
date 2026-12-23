/// When the app asks who is using it.
public struct AppLock: Hashable, Sendable {
    /// Seconds the app can be away before it locks.
    public enum Delay: Int, CaseIterable, Sendable { case rightAway = 0, minute = 60, fiveMinutes = 300 }

    public private(set) var isOn: Bool
    public var delay: Delay
    public private(set) var isLocked: Bool
    /// Not a date, because the iPhone's clock can be set back.
    private var leftAt: ContinuousClock.Instant?

    /// An app that was just opened starts locked, however short it was closed.
    public init(isOn: Bool = false, delay: Delay = .rightAway) {
        self.isOn = isOn
        self.delay = delay
        isLocked = isOn
    }

    /// Does nothing while locked.
    public mutating func turn(on: Bool) {
        if !isLocked { isOn = on }
    }

    public mutating func unlock() {
        isLocked = false
        leftAt = nil
    }

    public mutating func leave(at time: ContinuousClock.Instant) {
        leftAt = leftAt ?? time
        if isOn && delay == .rightAway { isLocked = true }
    }

    public mutating func comeBack(at time: ContinuousClock.Instant) {
        if isOn, let leftAt, time - leftAt >= .seconds(delay.rawValue) { isLocked = true }
        leftAt = nil
    }

    /// Whether to cover the app. It also is while not in use, so the app switcher shows no figures.
    public func hides(isInUse: Bool) -> Bool { isOn && (isLocked || !isInUse) }
}
