import Foundation

public enum StreakReward {
    public static let milestones = [3, 7, 14, 30, 100, 180, 365]
    /// A week, a month and a year get the full celebration.
    public static let major = [7, 30, 365]
}

/// No-spend days in a row. A day counts only once it is answered, so a forgotten entry can't earn a reward.
public struct StreakReport: Hashable, Sendable {
    public enum DayState: Sendable { case noSpend, spent, unanswered, outside }

    public let current: Int
    /// Longest streak without an unanswered day inside it.
    public let best: Int
    /// True when a past day inside the current streak still needs an answer. Rewards wait until then.
    public let isPaused: Bool
    /// Past days without an answer, oldest first. Today is not in the list.
    public let unanswered: [Day]

    private let breakingDays: Set<Day>
    private let answeredDays: Set<Day>
    private let startDay: Day
    private let today: Day

    public init(breakingDays: Set<Day>, answeredDays: Set<Day>, startDay: Day, today: Day) {
        self.breakingDays = breakingDays
        self.answeredDays = answeredDays
        self.startDay = startDay
        self.today = today

        var run = 0, best = 0, gap = false, paused = false
        var open: [Day] = []
        for offset in 0..<max(0, startDay.days(until: today) + 1) {
            let day = startDay.adding(days: offset)
            if breakingDays.contains(day) {
                (run, gap, paused) = (0, false, false)
            } else if answeredDays.contains(day) {
                paused = paused || gap
                (run, gap) = (run + 1, false)
                if !paused { best = max(best, run) }
            } else if day != today {
                open.append(day)
                // A gap before the first counted day says nothing about the streak.
                gap = run > 0
            }
        }
        current = run
        self.best = best
        isPaused = paused || gap
        unanswered = open
    }

    public func state(of day: Day) -> DayState {
        if day < startDay || day > today { return .outside }
        if breakingDays.contains(day) { return .spent }
        return answeredDays.contains(day) ? .noSpend : .unanswered
    }

    /// Rewards reached so far. They are kept when a streak ends.
    public var earned: [Int] { StreakReward.milestones.filter { $0 <= best } }

    /// The next one for the current streak, even if an earlier streak already earned it.
    public var nextReward: Int? { StreakReward.milestones.first { $0 > current } }

    public var daysToNextReward: Int? { nextReward.map { $0 - current } }
}

extension Ledger {
    /// Days with streak-breaking spending, and days answered by logging anything.
    /// EMI instalments post by themselves, so they do neither. Family accounts don't count.
    public func streakDays(ignoring categories: Set<UUID>) -> (breaking: Set<Day>, answered: Set<Day>) {
        var breaking = Set<Day>(), answered = Set<Day>()
        for entry in entries where entry.emi == nil && (accountsByID[entry.accountID]?.owner ?? .mine) == .mine {
            answered.insert(entry.day)
            if entry.kind == .expense, !(entry.categoryID.map(categories.contains) ?? false) {
                breaking.insert(entry.day)
            }
        }
        return (breaking, answered)
    }
}
