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
    /// The unanswered days that still matter: those after the last spend.
    public let toAnswer: [Day]
    /// First day of the current streak, or nil without one.
    public let start: Day?

    /// The first day that counts.
    public let startDay: Day

    private let breakingDays: Set<Day>
    private let answeredDays: Set<Day>
    private let today: Day

    public init(breakingDays: Set<Day>, answeredDays: Set<Day>, startDay: Day, today: Day) {
        self.breakingDays = breakingDays
        self.answeredDays = answeredDays
        self.startDay = startDay
        self.today = today

        var run = 0, best = 0, gap = false, paused = false
        var open: [Day] = [], recent: [Day] = []
        var start: Day?
        for offset in 0..<max(0, startDay.days(until: today) + 1) {
            let day = startDay.adding(days: offset)
            if breakingDays.contains(day) {
                (run, gap, paused) = (0, false, false)
                (start, recent) = (nil, [])
            } else if answeredDays.contains(day) {
                paused = paused || gap
                (run, gap) = (run + 1, false)
                start = start ?? day
                if !paused { best = max(best, run) }
            } else if day != today {
                open.append(day)
                recent.append(day)
                // A gap before the first counted day says nothing about the streak.
                gap = run > 0
            }
        }
        current = run
        self.best = best
        isPaused = paused || gap
        unanswered = open
        toAnswer = recent
        self.start = start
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

extension StreakReport {
    /// Counting starts on the day the first entry was added, or on the first answered day if that is earlier.
    /// Imported history doesn't start it. Today counts only once the user says so, because more can still be spent.
    public init(ledger: Ledger, categories: CategoryTree, answers: Set<Day>, today: Day) {
        let logged = ledger.streakDays(ignoring: categories.safeForStreak)
        let firstAdded = ledger.streakEntries.filter { !$0.isImported }.map(\.createdAt).min().map { Day($0) }
        self.init(breakingDays: logged.breaking, answeredDays: logged.answered.subtracting([today]).union(answers),
                  startDay: min([firstAdded, answers.min()].compactMap(\.self).min() ?? today, today), today: today)
    }

    /// The reward to celebrate now, or nil. `seen` holds, for each reward, the first day of the streak it was last celebrated in.
    /// When several are new, a big one goes before a small one.
    public func newReward(seen: [Int: Day]) -> Int? {
        guard let start, !isPaused else { return nil }
        let new = reached.filter { days in seen[days].map { $0 < start } ?? true }
        return new.last(where: StreakReward.major.contains) ?? new.last
    }

    /// Rewards the current streak is long enough for.
    public var reached: [Int] { StreakReward.milestones.filter { $0 <= current } }
}

private extension CategoryTree {
    /// Categories the user can spend on without ending a streak.
    var safeForStreak: Set<UUID> { Set(all.filter { !$0.breaksStreak }.map(\.id)) }
}

extension Ledger {
    /// The spends on `day` that ended a streak.
    public func streakBreakers(on day: Day, categories: CategoryTree) -> [LedgerEntry] {
        streakEntries.filter { $0.day == day && breaksStreak($0, ignoring: categories.safeForStreak) }
    }

    private func breaksStreak(_ entry: LedgerEntry, ignoring safe: Set<UUID>) -> Bool {
        entry.kind == .expense && !entry.paysLoan && !(entry.categoryID.map(safe.contains) ?? false)
    }

    fileprivate var streakEntries: [LedgerEntry] {
        activity.filter { !$0.addsItself && (accountsByID[$0.accountID]?.owner ?? .mine) == .mine }
    }

    /// Days with streak-breaking spending, and days answered by logging anything.
    /// Buying on EMI counts on the day it was bought. Instalments and repeating entries add themselves, so they do neither. Family accounts don't count.
    public func streakDays(ignoring categories: Set<UUID>) -> (breaking: Set<Day>, answered: Set<Day>) {
        var breaking = Set<Day>(), answered = Set<Day>()
        for entry in streakEntries {
            answered.insert(entry.day)
            if breaksStreak(entry, ignoring: categories) { breaking.insert(entry.day) }
        }
        return (breaking, answered)
    }
}

/// Where a category's "breaks my streak" switch starts: only avoidable spending ends a streak. The user can change it.
public enum StreakDefault {
    private static let avoidable: Set<String> = [
        "junk", "snack", "restaurant", "dining", "eating", "takeaway", "party", "shopping", "movie", "entertainment",
        "game", "gaming", "alcohol", "smoking",
    ]
    private static let needed: Set<String> = [
        "home", "house", "household", "rent", "maintenance", "electricity", "water", "gas", "internet", "wifi", "broadband",
        "recharge", "bill", "maid", "emi", "loan", "insurance", "tax", "taxes", "health", "hospital", "doctor", "medicine",
        "medical", "pharmacy", "gym", "yoga", "diet", "food", "grocery", "groceries", "milk", "vegetable", "fruit",
        "transport", "transportation", "commute", "bus", "train", "metro", "fuel", "petrol", "diesel", "pet", "education",
        "school", "college", "tuition", "work", "office", "investment", "sip", "savings", "grooming", "haircut", "family",
    ]

    /// The category's own name decides, then the switch on its parent. An unknown name breaks the streak.
    public static func breaksStreak(_ name: String, inside parent: MoneyCategory? = nil) -> Bool {
        verdict(name) ?? parent?.breaksStreak ?? true
    }

    private static func verdict(_ name: String) -> Bool? {
        let words = name.lowercased().split { !$0.isLetter }.flatMap { word in
            word.hasSuffix("s") ? [String(word), String(word.dropLast())] : [String(word)]
        }
        if words.contains(where: avoidable.contains) { return true }
        return words.contains(where: needed.contains) ? false : nil
    }
}
