/// How this month's budget is going.
public struct BudgetReport: Hashable, Sendable {
    public enum Level: Sendable { case onTrack, watch, highAlert }

    public let budget: Money
    public let spent: Money
    public let emiStillDue: Money
    /// Days after today in this month.
    public let daysLeft: Int
    public let level: Level
    /// How much of the month has gone, from 0 to 1.
    public let elapsed: Double

    /// Nil when there is no budget to measure against.
    public init?(budget: Money, spent: Money, emiStillDue: Money = .zero, today: Day) {
        guard budget > .zero else { return nil }
        self.budget = budget
        self.spent = spent
        self.emiStillDue = emiStillDue
        let monthDays = today.inMonth.dayCount
        daysLeft = monthDays - today.day
        elapsed = Double(today.day) / Double(monthDays)

        let committed = (spent + emiStillDue).paise
        if committed * 10 >= budget.paise * 9 {
            level = .highAlert
        } else if committed * 2 >= budget.paise, committed * Int64(monthDays) > budget.paise * Int64(today.day) {
            level = .watch
        } else {
            level = .onTrack
        }
    }

    /// Negative when over budget.
    public var left: Money { budget - spent - emiStillDue }

    public var percent: Int { Int(spent.paise * 100 / budget.paise) }

    public var safePerDay: Money { Money(paise: max(0, left.paise) / Int64(max(1, daysLeft))) }
}
