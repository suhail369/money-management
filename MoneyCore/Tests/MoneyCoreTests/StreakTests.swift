import Foundation
import Testing
@testable import MoneyCore

@Suite struct StreakTests {
    let today = Sample.today
    let start = Day(2025, 1, 1)

    /// Days counted back from today; 0 is today.
    func ago(_ days: some Sequence<Int>) -> Set<Day> { Set(days.map { today.adding(days: -$0) }) }

    func report(spent: Set<Day> = [], answered: Set<Day>, start: Day? = nil) -> StreakReport {
        StreakReport(breakingDays: spent, answeredDays: answered, startDay: start ?? self.start, today: today)
    }

    @Test func aWeekEarnsAReward() {
        let r = report(answered: ago(0..<7), start: today.adding(days: -6))
        #expect(r.current == 7)
        #expect(r.best == 7)
        #expect(!r.isPaused)
        #expect(r.earned == [3, 7])
        #expect(r.nextReward == 14)
        #expect(r.daysToNextReward == 7)
    }

    @Test func spendingEndsIt() {
        #expect(report(spent: ago([1]), answered: ago(2..<10)).current == 0)
        #expect(report(spent: ago([0]), answered: ago(1..<10)).current == 0)
        #expect(report(spent: ago([3]), answered: ago(0..<20)).current == 3)
        #expect(report(spent: ago([3]), answered: ago(0..<20)).best == 16)
    }

    @Test func todayDoesNotEndItWhileUnanswered() {
        let r = report(answered: ago(1..<6), start: today.adding(days: -5))
        #expect(r.current == 5)
        #expect(!r.isPaused)
        #expect(r.unanswered.isEmpty)
    }

    @Test func anUnansweredDayPausesAndHoldsTheReward() {
        let r = report(answered: ago([0, 1, 2, 4, 5, 6, 7]), start: today.adding(days: -7))
        #expect(r.current == 7)
        #expect(r.isPaused)
        #expect(r.unanswered == [today.adding(days: -3)])
        // Four sure days came before the gap, so 3 is earned and 7 has to wait.
        #expect(r.best == 4)
        #expect(r.earned == [3])
    }

    @Test func rewardsAreKeptWhenAStreakEnds() {
        let r = report(spent: ago([0]), answered: ago(1..<8), start: today.adding(days: -7))
        #expect(r.current == 0)
        #expect(r.best == 7)
        #expect(r.earned == [3, 7])
        #expect(r.nextReward == 3)
    }

    @Test func aForgottenSpendCorrectsIt() {
        let answered = ago(0..<10)
        #expect(report(answered: answered).current == 10)
        let corrected = report(spent: ago([4]), answered: answered)
        #expect(corrected.current == 4)
        #expect(corrected.best == 5)
    }

    @Test func daysBeforeTheStartAreIgnored() {
        let r = report(answered: ago(0..<30), start: today.adding(days: -4))
        #expect(r.current == 5)
        #expect(r.unanswered.isEmpty)
    }

    @Test func emptyAndFullYear() {
        #expect(report(answered: [], start: today).current == 0)
        #expect(report(answered: [], start: today).nextReward == 3)
        let year = report(answered: ago(0..<365), start: today.adding(days: -364))
        #expect(year.current == 365)
        #expect(year.nextReward == nil)
        #expect(year.earned.contains(365))
    }

    @Test func statesForTheCalendar() {
        let r = report(spent: ago([2]), answered: ago([1]))
        #expect(r.state(of: today.adding(days: -2)) == .spent)
        #expect(r.state(of: today.adding(days: -1)) == .noSpend)
        #expect(r.state(of: today.adding(days: -3)) == .unanswered)
        #expect(r.state(of: today.adding(days: 1)) == .outside)
        #expect(r.state(of: start.adding(days: -1)) == .outside)
    }

    @Test func onlyRealSpendingBreaksADay() {
        func day(_ d: Int) -> Day { Day(2026, 12, d) }
        var instalment = Sample.spend(1_000, from: Sample.soloCard, day: day(1))
        instalment.emi = EMILink(planID: UUID(), number: 1)
        let refund = LedgerEntry(kind: .refund, day: day(2), createdAt: Sample.at(9), amount: Money(rupees: 5), accountID: Sample.bank)
        let days = Sample.ledger([
            instalment, refund,
            Sample.transfer(500, from: Sample.bank, to: Sample.soloCard, day: day(3)),
            Sample.spend(9_000, day: day(4), category: Sample.rent),
            Sample.spend(50, from: Sample.family, day: day(5)),
            Sample.spend(75, day: day(6), category: Sample.food),
            Sample.spend(20, day: day(7)),
        ]).streakDays(ignoring: [Sample.rent])
        #expect(days.breaking == [day(6), day(7)])
        #expect(days.answered == [day(2), day(3), day(4), day(6), day(7)])
    }
}

@Suite struct StreakDefaultTests {
    @Test(arguments: [
        // Needed, so the streak is safe.
        ("Rent", "Home", false), ("Home", nil, false), ("Ongoing EMIs", nil, false), ("Medicine", "Health", false),
        ("Food", nil, false), ("Healthy Food", "Food", false), ("Mobile recharge", "Personal", false),
        ("Card one", "Ongoing EMIs", false), ("Taxi", "Transportation", false), ("ELECTRICITY BILL", nil, false),
        // Avoidable, even inside a needed category.
        ("Junk Food", "Food", true), ("Eating out", "Food", true), ("Home shopping", nil, true),
        ("Shopping", nil, true), ("Shoes", "Shopping", true), ("Movie", "Culture", true),
        // Unknown names break it, so a reward is never given too easily.
        ("Something new", nil, true), ("", nil, true),
        // Only whole words count: "parent" holds "rent", "premium" holds "emi".
        ("Apparent", nil, true), ("Premium apps", nil, true),
    ] as [(String, String?, Bool)])
    func startsWith(name: String, parent: String?, breaks: Bool) {
        let parent = parent.map { MoneyCategory(name: $0, breaksStreak: StreakDefault.breaksStreak($0)) }
        #expect(StreakDefault.breaksStreak(name, inside: parent) == breaks)
    }

    @Test func subcategoryFollowsTheSwitchTheUserSetOnItsParent() {
        let home = MoneyCategory(name: "Home", breaksStreak: true)
        #expect(StreakDefault.breaksStreak("Curtains", inside: home))
        #expect(!StreakDefault.breaksStreak("Rent", inside: home))
    }
}
