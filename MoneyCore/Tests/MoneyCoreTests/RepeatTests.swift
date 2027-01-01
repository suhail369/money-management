import Foundation
import Testing
@testable import MoneyCore

@Suite struct RepeatTests {
    let today = Sample.today
    let january = Day(2027, 1, 31)

    func rent(_ rupees: Int64 = 12_000, from account: UUID = Sample.bank, day: Day = Sample.today, category: UUID? = Sample.rent) -> LedgerEntry {
        var entry = Sample.spend(rupees, from: account, day: day, category: category)
        (entry.note, entry.details) = ("Flat rent", "Paid to the owner")
        return entry
    }

    func rule(_ frequency: Frequency = .monthly, _ entry: LedgerEntry? = nil, next: Day? = nil, today: Day = Sample.today) -> RepeatRule {
        RepeatRule(repeating: entry ?? rent(), RepeatTerms(frequency, next: next), today: today)
    }

    func ledger(_ rules: [RepeatRule], _ entries: [LedgerEntry] = [], _ checkpoints: [Checkpoint] = [], hidden: Set<UUID> = []) -> Ledger {
        var accounts = Sample.accounts
        for index in accounts.indices where hidden.contains(accounts[index].id) { accounts[index].isHidden = true }
        return Ledger(accounts: accounts, groups: Sample.groups, entries: entries, checkpoints: checkpoints, repeats: rules)
    }

    // MARK: Which days

    /// The first days after `start`, which is a day of its own.
    func days(_ frequency: Frequency, from start: Day, _ count: Int = 4) -> [Day] {
        var days: [Day] = [], last = start
        for _ in 0..<count {
            last = frequency.first(from: start, after: last)
            days.append(last)
        }
        return days
    }

    @Test(arguments: [
        (.daily, [Day(2026, 12, 24), Day(2026, 12, 25), Day(2026, 12, 26), Day(2026, 12, 27)]),
        (.weekdays, [Day(2026, 12, 24), Day(2026, 12, 25), Day(2026, 12, 28), Day(2026, 12, 29)]),
        (.weekends, [Day(2026, 12, 26), Day(2026, 12, 27), Day(2027, 1, 2), Day(2027, 1, 3)]),
        (.weekly, [Day(2026, 12, 30), Day(2027, 1, 6), Day(2027, 1, 13), Day(2027, 1, 20)]),
        (.twoWeekly, [Day(2027, 1, 6), Day(2027, 1, 20), Day(2027, 2, 3), Day(2027, 2, 17)]),
        (.fourWeekly, [Day(2027, 1, 20), Day(2027, 2, 17), Day(2027, 3, 17), Day(2027, 4, 14)]),
        (.monthly, [Day(2027, 1, 23), Day(2027, 2, 23), Day(2027, 3, 23), Day(2027, 4, 23)]),
        (.monthEnd, [Day(2026, 12, 31), Day(2027, 1, 31), Day(2027, 2, 28), Day(2027, 3, 31)]),
        (.twoMonthly, [Day(2027, 2, 23), Day(2027, 4, 23), Day(2027, 6, 23), Day(2027, 8, 23)]),
        (.threeMonthly, [Day(2027, 3, 23), Day(2027, 6, 23), Day(2027, 9, 23), Day(2027, 12, 23)]),
        (.fourMonthly, [Day(2027, 4, 23), Day(2027, 8, 23), Day(2027, 12, 23), Day(2028, 4, 23)]),
        (.sixMonthly, [Day(2027, 6, 23), Day(2027, 12, 23), Day(2028, 6, 23), Day(2028, 12, 23)]),
        (.yearly, [Day(2027, 12, 23), Day(2028, 12, 23), Day(2029, 12, 23), Day(2030, 12, 23)]),
    ] as [(Frequency, [Day])])
    func everyFrequencyFindsItsDays(frequency: Frequency, expected: [Day]) {
        // 23 Dec 2026 is a Wednesday.
        #expect(days(frequency, from: today) == expected)
    }

    @Test func theListHasEveryFrequencyOnceWithItsOwnName() {
        #expect(Frequency.allCases.count == 13)
        #expect(Set(Frequency.allCases.map(\.title)).count == 13)
    }

    @Test func aShortMonthUsesItsLastDayAndTheNextOneGoesBack() {
        #expect(days(.monthly, from: january) == [Day(2027, 2, 28), Day(2027, 3, 31), Day(2027, 4, 30), Day(2027, 5, 31)])
        #expect(days(.monthly, from: Day(2027, 1, 30), 2) == [Day(2027, 2, 28), Day(2027, 3, 30)])
        #expect(days(.monthEnd, from: Day(2028, 1, 31), 2) == [Day(2028, 2, 29), Day(2028, 3, 31)])
        // Started on 29 February.
        #expect(days(.yearly, from: Day(2028, 2, 29)) == [Day(2029, 2, 28), Day(2030, 2, 28), Day(2031, 2, 28), Day(2032, 2, 29)])
    }

    @Test func theFirstDayCanBeTheStartItself() {
        #expect(Frequency.weekly.first(from: today, after: today.adding(days: -1)) == today)
        #expect(Frequency.weekly.first(from: today, after: Day(2020, 1, 1)) == today)
        #expect(Frequency.monthly.first(from: january, after: today) == january)
        // Long after the start, too.
        #expect(Frequency.monthly.first(from: Day(1999, 12, 31), after: Day(2027, 2, 27)) == Day(2027, 2, 28))
        #expect(Frequency.monthly.first(from: Day(1999, 12, 31), after: Day(2027, 2, 28)) == Day(2027, 3, 31))
        #expect(Frequency.fourWeekly.first(from: Day(1999, 12, 29), after: today).days(until: Day(1999, 12, 29)) % 28 == 0)
    }

    // MARK: Setting it up

    @Test func aRepeatKeepsWhatItAddsAndStartsAfterToday() {
        let source = rent(), new = rule(.monthly, source)
        #expect(new.id == source.id && new.start == today && new.doneThrough == today && new.next == Day(2027, 1, 23))
        #expect(new.entry == EntryTemplate(source))
        #expect(new.entry.note == "Flat rent" && new.entry.details == "Paid to the owner" && new.entry.amount == Money(rupees: 12_000))
    }

    @Test func nothingIsFilledInForDaysGoneBy() {
        // Weekly since 2 Dec: 9, 16 and today, 23 Dec, may already be there.
        #expect(rule(.weekly, rent(day: Day(2026, 12, 2))).next == Day(2026, 12, 30))
        #expect(rule(.monthly, rent(day: Day(2025, 3, 31))).next == Day(2026, 12, 31))
        #expect(rule(.monthly, rent(day: Day(2025, 3, 5))).next == Day(2027, 1, 5))
    }

    @Test func anEntryStillToComeIsTheFirstOne() {
        let new = rule(.weekly, rent(day: Day(2027, 1, 1)))
        #expect(new.next == Day(2027, 1, 8))
        #expect(new.entries(through: Day(2027, 1, 7)).isEmpty)
    }

    @Test func anotherNextDayCountsFromThere() {
        let moved = rule(.monthly, next: Day(2027, 1, 5))
        #expect(moved.next == Day(2027, 1, 5) && moved.start == Day(2027, 1, 5))
        #expect(moved.days(after: today, through: Day(2027, 3, 31)) == [Day(2027, 1, 5), Day(2027, 2, 5), Day(2027, 3, 5)])
        // Never today or before, whatever is picked.
        #expect(rule(.weekly, next: today).next == Day(2026, 12, 30))
        #expect(rule(.weekly, next: Day(2026, 12, 1)).next == Day(2026, 12, 29))
        // A day that doesn't fit leads to the first one that does.
        #expect(rule(.weekdays, next: Day(2027, 1, 2)).next == Day(2027, 1, 4))
        #expect(rule(.monthEnd, next: Day(2027, 2, 10)).next == Day(2027, 2, 28))
        // The add screen shows the same day before there is an entry.
        for terms in [RepeatTerms(.weekly), RepeatTerms(.weekdays, next: Day(2027, 1, 2)), RepeatTerms(.monthly, next: today)] {
            #expect(terms.first(after: Day(2026, 12, 2), today: today) == RepeatRule(repeating: rent(day: Day(2026, 12, 2)), terms, today: today).next)
        }
    }

    // MARK: Adding what is due

    @Test func addsMissedDaysEachOnItsOwnDate() {
        let rule = rule(.weekly)
        #expect(rule.entries(through: Day(2026, 12, 29)).isEmpty)
        let due = rule.entries(through: Day(2027, 1, 13))
        #expect(due.map(\.day) == [Day(2026, 12, 30), Day(2027, 1, 6), Day(2027, 1, 13)])
        #expect(due.allSatisfy { $0.repeatID == rule.id && EntryTemplate($0) == rule.entry && !$0.isImported && $0.emi == nil })
        #expect(Set(due.map(\.id)).count == 3)
        // The same ones again, whenever they are made.
        #expect(rule.entries(through: Day(2027, 1, 20)).prefix(3).elementsEqual(due))
    }

    @Test func postingMovesOnSoNothingIsAddedTwiceOrComesBack() {
        let rules = [rule(.weekly), rule(.yearly)]
        let first = ledger(rules).dueRepeats(on: Day(2027, 1, 6))
        #expect(first.entries.count == 2)
        #expect(first.rules.map(\.id) == [rules[0].id] && first.rules[0].doneThrough == Day(2027, 1, 6))
        // One of them was deleted since. It stays gone.
        let later = ledger([first.rules[0], rules[1]], [first.entries[0]])
        #expect(later.dueRepeats(on: Day(2027, 1, 6)).entries.isEmpty && later.dueRepeats(on: Day(2027, 1, 6)).rules.isEmpty)
        #expect(later.dueRepeats(on: Day(2027, 1, 13)).entries.map(\.day) == [Day(2027, 1, 13)])
        // The clock went back.
        #expect(later.dueRepeats(on: today).entries.isEmpty)
        // An entry that is already there is never added over.
        #expect(ledger(rules, first.entries).dueRepeats(on: Day(2027, 1, 6)).entries.isEmpty)
    }

    @Test func aHiddenAccountSkipsItsDays() {
        let transfer = rule(.weekly, Sample.transfer(500, from: Sample.bank, to: Sample.savings))
        for hidden in [Sample.bank, Sample.savings] {
            let ledger = ledger([transfer], hidden: [hidden])
            #expect(ledger.isPaused(transfer))
            let due = ledger.dueRepeats(on: Day(2027, 1, 6))
            #expect(due.entries.isEmpty && due.rules.first?.doneThrough == Day(2027, 1, 6))
            #expect(due.rules.first?.next == Day(2027, 1, 13))
        }
        #expect(!ledger([transfer], hidden: [Sample.family]).isPaused(transfer))
    }

    @Test func anEntryKnowsItsRepeat() {
        let source = rent(), rule = rule(.weekly, source), due = rule.entries(through: Day(2026, 12, 30))
        let ledger = ledger([rule], [source] + due)
        #expect(ledger.repeatRule(for: source) == rule)
        #expect(ledger.repeatRule(for: due[0]) == rule)
        #expect(ledger.repeatRule(for: rent()) == nil)
        #expect(ledger.isRepeating(source) && ledger.isRepeating(due[0]) && !ledger.isRepeating(rent()))
        #expect(ledger.adding(rent()).repeats == [rule])
        // After it was stopped.
        let stopped = self.ledger([], [source] + due)
        #expect(stopped.repeatRule(for: due[0]) == nil && stopped.isRepeating(due[0]) && !stopped.isRepeating(source))
    }

    // MARK: Changing it

    @Test func changingWhatItAddsKeepsItsDays() {
        var new = rent(13_000)
        new.id = UUID()
        let old = rule(.monthly, rent(day: january), today: january)
        let changed = old.changed(to: EntryTemplate(new), RepeatTerms(.monthly), today: january)
        #expect(changed.id == old.id && changed.createdAt == old.createdAt && changed.entry.amount == Money(rupees: 13_000))
        #expect(changed.next == Day(2027, 2, 28) && changed.start == january)
        #expect(changed.entries(through: Day(2027, 3, 31)).map(\.amount) == [Money(rupees: 13_000), Money(rupees: 13_000)])
    }

    @Test func changingHowOftenKeepsTheNextDay() {
        let old = rule(.monthly)
        let weekly = old.changed(to: old.entry, RepeatTerms(.weekly), today: today)
        #expect(weekly.next == Day(2027, 1, 23))
        #expect(weekly.days(after: today, through: Day(2027, 2, 6)) == [Day(2027, 1, 23), Day(2027, 1, 30), Day(2027, 2, 6)])
        let moved = old.changed(to: old.entry, RepeatTerms(.monthly, next: Day(2027, 1, 2)), today: today)
        #expect(moved.next == Day(2027, 1, 2) && moved.frequency == .monthly)
        #expect(old.changed(to: old.entry, RepeatTerms(.monthly, next: old.next), today: today) == old)
    }

    // MARK: Balances

    @Test func countsInBalancesFromItsDay() {
        let rule = rule(.weekly), checkpoint = Sample.confirmed(.account(Sample.bank), rupees: 50_000)
        let ledger = ledger([rule], rule.entries(through: Day(2027, 1, 6)), [checkpoint])
        #expect(ledger.balance(of: Sample.bank, on: today) == Money(rupees: 50_000))
        #expect(ledger.balance(of: Sample.bank, on: Day(2026, 12, 30)) == Money(rupees: 38_000))
        #expect(ledger.balance(of: Sample.bank, on: Day(2027, 1, 6)) == Money(rupees: 26_000))
    }

    @Test func onTheDayABalanceIsConfirmedItIsAlreadyInThatBalance() throws {
        let rule = rule(.daily, rent(day: Day(2026, 12, 20)), today: Day(2026, 12, 20))
        let due = rule.entries(through: today)
        // Early in the morning, before anything else that day.
        let checkpoint = Sample.confirmed(.account(Sample.bank), rupees: 50_000, hour: 1)
        let ledger = ledger([rule], due, [checkpoint])
        #expect(ledger.balance(of: Sample.bank, on: today) == Money(rupees: 50_000))
        #expect(!ledger.needsInclusionAnswer(due[2], side: .from))

        // The confirm screen lists it, so it can be left out and is remembered as left out.
        #expect(ledger.reviewItems(for: .account(Sample.bank), on: today).map(\.entry.day) == [today, Day(2026, 12, 22), Day(2026, 12, 21)])
        var pending = due[2]
        pending.fromChoice = InclusionChoice(checkpointID: checkpoint.id, isIncluded: false)
        let left = self.ledger([rule], [pending], [checkpoint])
        #expect(left.balance(of: Sample.bank, on: today) == Money(rupees: 38_000))
        #expect(left.reviewItems(for: .account(Sample.bank), on: Day(2027, 1, 20)).map(\.wasPending) == [true])
    }

    // MARK: Budget and what is still to come

    @Test func theBudgetKeepsWhatIsDueThisMonth() {
        let rules = [
            rule(.weekly, rent(500)), rule(.monthly, rent(900, day: Day(2026, 11, 28))), rule(.monthEnd, rent(70, category: Sample.food)),
            rule(.weekly, rent(4_000, from: Sample.family)), rule(.daily, Sample.transfer(1_000, from: Sample.bank, to: Sample.savings, fee: 5)),
        ]
        // 30 Dec, 28 Dec, 31 Dec, and a fee on each of 8 days.
        let ledger = ledger(rules)
        #expect(ledger.stillDue(after: today) == Money(rupees: 500 + 900 + 70 + 8 * 5))
        #expect(ledger.stillDue(after: today, in: [Sample.rent]) == Money(rupees: 1_400))
        #expect(ledger.stillDue(after: Day(2026, 12, 31)) == .zero)
        #expect(self.ledger(rules, hidden: [Sample.bank]).stillDue(after: today) == .zero)

        let report = BudgetReport(budget: Money(rupees: 2_000), spent: Money(rupees: 400), stillDue: ledger.stillDue(after: today, in: [Sample.rent]), today: today)
        #expect(report?.left == Money(rupees: 200) && report?.level == .highAlert)
    }

    @Test func whatWasAddedOrDeletedIsNoLongerDue() {
        var rule = rule(.weekly)
        rule.doneThrough = Day(2026, 12, 30)
        #expect(ledger([rule]).stillDue(after: today) == .zero)
        #expect(ledger([rule]).stillToCome(after: today).count == 0)
    }

    @Test func instalmentsAndRepeatsAreKeptTogether() {
        let plan = EMIPlan(buying: Sample.spend(6_000, from: Sample.soloCard, day: Day(2026, 11, 30), category: Sample.shoes), terms: EMITerms(count: 6))
        let ledger = Ledger(accounts: Sample.accounts, plans: [plan], repeats: [rule(.weekly, rent(500))])
        #expect(ledger.stillDue(after: today) == Money(rupees: 1_500))
        #expect(ledger.stillDue(after: today, in: [Sample.shoes]) == Money(rupees: 1_000))
    }

    @Test func tellsWhatIsStillToComeThisMonth() {
        let salary = LedgerEntry(kind: .income, day: Day(2026, 11, 30), createdAt: Sample.at(9), amount: Money(rupees: 80_000), accountID: Sample.bank)
        let ledger = ledger([rule(.weekly), rule(.monthly, salary), rule(.weekly, rent(300, from: Sample.family)), rule(.weekly, Sample.transfer(1_000, from: Sample.bank, to: Sample.savings))])
        let coming = ledger.stillToCome(after: today)
        #expect(coming.count == 4)
        #expect(coming.spent == Money(rupees: 12_000) && coming.received == Money(rupees: 80_000))
        #expect(ledger.stillToCome(after: Day(2026, 12, 30)) == StillToCome())
    }

    // MARK: Streaks, notes and the add screen

    @Test func oneAddedByItselfNeitherEndsAStreakNorAnswersTheDay() {
        let source = rent(80, day: Day(2026, 12, 20), category: Sample.food)
        let rule = rule(.daily, source, today: Day(2026, 12, 20)), due = rule.entries(through: today)
        let days = ledger([rule], [source] + due).streakDays(ignoring: [])
        #expect(days.breaking == [Day(2026, 12, 20)] && days.answered == [Day(2026, 12, 20)])
    }

    @Test func itDoesNotChangeWhatTheAddScreenStartsWith() {
        let mine = Sample.spend(10, from: Sample.savings, created: Sample.at(8, day: 1))
        let rule = rule(.daily, rent()), due = rule.entries(through: Day(2026, 12, 31))
        #expect(ledger([rule], [mine] + due).draft(.expense, on: Day(2026, 12, 31)).accountID == Sample.savings)
    }

    @Test func aRepeatedNoteCountsOnce() {
        let rule = rule(.daily), due = rule.entries(through: Day(2027, 1, 5))
        var often = Sample.spend(5), again = Sample.spend(6)
        (often.note, again.note) = ("Flat tyre", "Flat tyre")
        #expect(NoteIndex(entries: [rent(), often, again] + due).suggestions(for: "flat").map(\.text) == ["Flat tyre", "Flat rent"])
    }

    @Test func itCanEndOnADay() {
        // 23 January, February and March. The entry itself isn't counted.
        let terms = RepeatTerms(.monthly, last: Day(2027, 3, 30)), rule = RepeatRule(repeating: rent(), terms, today: today)
        #expect(rule.last == Day(2027, 3, 30) && rule.left == 3 && !rule.hasEnded)
        #expect(terms.left(after: today, today: today) == 3)
        #expect(RepeatTerms(.monthly, next: Day(2027, 1, 31), last: Day(2027, 3, 30)).left(after: today, today: today) == 2)
        #expect(RepeatTerms(.monthly).left(after: today, today: today) == nil)
        #expect(ledger([rule]).dueRepeats(on: Day(2028, 1, 1)).entries.map(\.day) == [Day(2027, 1, 23), Day(2027, 2, 23), Day(2027, 3, 23)])
        #expect(ledger([rule]).draft(editing: rule).repeats == RepeatTerms(.monthly, last: Day(2027, 3, 30)))
        #expect(rule.changed(to: rule.entry, RepeatTerms(.monthly), today: today).last == nil)
        #expect(rule.changed(to: rule.entry, RepeatTerms(.monthly, last: Day(2027, 1, 22)), today: today).hasEnded)
    }

    @Test func aDraftKeepsWhatRepeats() {
        let transfer = Sample.transfer(500, from: Sample.bank, to: Sample.savings, fee: 5)
        let rule = rule(.weekly, transfer), draft = ledger([rule]).draft(editing: rule)
        #expect(draft.id == rule.id && draft.kind == .transfer && draft.day == rule.next && draft.repeats == RepeatTerms(.weekly))
        #expect(draft.amount == Money(rupees: 500) && draft.fee == Money(rupees: 5) && draft.toAccountID == Sample.savings)
    }
}
