import Foundation
import Testing
@testable import MoneyCore

/// The streak worked out from what the user logged and answered.
@Suite struct StreakLedgerTests {
    let today = Sample.today
    let categories = CategoryTree([MoneyCategory(id: Sample.food, name: "Eating out"), MoneyCategory(id: Sample.rent, name: "Rent", breaksStreak: false)])

    func ago(_ days: Int) -> Day { today.adding(days: -days) }
    func answers(_ days: some Sequence<Int>) -> Set<Day> { Set(days.map(ago)) }

    func needed(_ daysAgo: Int, added: Int? = nil) -> LedgerEntry {
        Sample.spend(500, day: ago(daysAgo), created: ago(added ?? daysAgo).date(), category: Sample.rent)
    }

    func avoidable(_ daysAgo: Int) -> LedgerEntry {
        Sample.spend(80, day: ago(daysAgo), created: ago(daysAgo).date(), category: Sample.food)
    }

    func streak(_ entries: [LedgerEntry] = [], answers: Set<Day> = []) -> StreakReport {
        StreakReport(ledger: Sample.ledger(entries), categories: categories, answers: answers, today: today)
    }

    @Test func todayWaitsForAnAnswerEvenWhenSomethingNeededIsLogged() {
        let logged = [needed(2), needed(1), needed(0)]
        #expect(streak(logged).current == 2)
        #expect(streak(logged).state(of: today) == .unanswered)
        #expect(streak(logged, answers: [today]).current == 3)
        #expect(streak(logged, answers: [today]).state(of: today) == .noSpend)
    }

    @Test func avoidableSpendingWinsOverAnAnswer() {
        let result = streak([needed(3), avoidable(0)], answers: answers(0..<3))
        #expect(result.current == 0)
        #expect(result.state(of: today) == .spent)
        #expect(result.best == 3)
    }

    @Test func countsFromTheDayTheFirstEntryWasAdded() {
        // Dated long ago, but added three days ago.
        let result = streak([needed(40, added: 3)], answers: answers(0..<3))
        #expect(result.state(of: ago(4)) == .outside)
        #expect(result.state(of: ago(3)) == .unanswered)
        #expect(result.current == 3)
    }

    @Test func importedHistoryDoesNotStartIt() {
        var imported = needed(5)
        imported.isImported = true
        #expect(streak([imported]).state(of: ago(5)) == .outside)
        #expect(streak([imported, needed(6)]).state(of: ago(5)) == .noSpend)
    }

    @Test func anAnswerCanStartItAndNothingIsAskedBefore() {
        #expect(streak(answers: [today]).current == 1)
        #expect(streak().current == 0)
        #expect(streak().toAnswer.isEmpty)
        #expect(streak().state(of: today) == .unanswered)
    }

    @Test func asksOnlyAboutDaysSinceTheLastSpend() {
        let result = streak([needed(9), avoidable(6)], answers: answers([4, 3, 1]))
        #expect(result.unanswered == [ago(8), ago(7), ago(5), ago(2)])
        #expect(result.toAnswer == [ago(5), ago(2)])
        #expect(streak([needed(2)]).toAnswer == [ago(1)])
    }

    @Test func namesWhatEndedIt() {
        let withoutCategory = Sample.spend(20, day: today)
        let ledger = Sample.ledger([
            avoidable(0), needed(0), avoidable(1), withoutCategory,
            Sample.spend(50, from: Sample.family, day: today, category: Sample.food),
            Sample.transfer(500, from: Sample.bank, to: Sample.soloCard, day: today),
        ])
        let found = ledger.streakBreakers(on: today, categories: categories)
        #expect(Set(found.map(\.amount)) == [Money(rupees: 80), Money(rupees: 20)])
        #expect(ledger.streakBreakers(on: ago(3), categories: categories).isEmpty)
    }

    @Test func knowsWhereCountingBegins() {
        #expect(streak([needed(5)]).startDay == ago(5))
        #expect(streak([needed(5)], answers: [ago(8)]).startDay == ago(8))
        #expect(streak().startDay == today)
    }

    @Test func knowsWhenTheCurrentStreakBegan() {
        #expect(streak([avoidable(6)], answers: answers([4, 3, 2])).start == ago(4))
        #expect(streak([avoidable(6)]).start == nil)
        #expect(streak([avoidable(0)], answers: answers(1..<4)).start == nil)
    }
}

@Suite struct StreakRewardTests {
    let today = Sample.today
    func ago(_ days: Int) -> Day { today.adding(days: -days) }

    /// A streak of `days` that ends today.
    func streak(_ days: Int, missing: Int? = nil) -> StreakReport {
        StreakReport(breakingDays: [ago(days)], answeredDays: Set((0..<days).filter { $0 != missing }.map(ago)), startDay: ago(days), today: today)
    }

    @Test func isGivenOncePerStreak() {
        #expect(streak(6).newReward(seen: [3: ago(5)]) == nil)
        #expect(streak(7).newReward(seen: [3: ago(6)]) == 7)
        #expect(streak(8).newReward(seen: [3: ago(7), 7: ago(7)]) == nil)
        #expect(streak(2).newReward(seen: [:]) == nil)
        #expect(streak(3).newReward(seen: [:]) == 3)
    }

    @Test func isGivenAgainInALaterStreak() {
        #expect(streak(7).newReward(seen: [3: ago(6), 7: ago(60)]) == 7)
    }

    @Test func isNotRepeatedWhenTheStreakTurnsOutLonger() {
        // Seen when the streak seemed to begin 7 days ago. An older spend was then deleted.
        #expect(streak(10).newReward(seen: [3: ago(7), 7: ago(7)]) == nil)
    }

    @Test func waitsWhileADayIsUnanswered() {
        let paused = streak(9, missing: 4)
        #expect(paused.current == 8)
        #expect(paused.newReward(seen: [:]) == nil)
    }

    @Test func aBigOneGoesBeforeASmallOne() {
        #expect(streak(15).newReward(seen: [:]) == 7)
        #expect(streak(31).newReward(seen: [:]) == 30)
        #expect(streak(15).newReward(seen: [3: ago(14), 7: ago(14)]) == 14)
    }
}
