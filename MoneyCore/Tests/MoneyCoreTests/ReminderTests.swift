import Foundation
import Testing
@testable import MoneyCore

/// Today is 23 Dec 2026, 10 in the morning. Cards have their statement on the 6th, due on the 26th.
@Suite struct ReminderTests {
    let card = Sample.soloCard
    let days = BillDays(statement: 6, due: 26, since: Day(2026, 11, 1))
    let bills = ReminderSettings(bills: true)
    let ten = 10 * 60

    func ledger(_ entries: [LedgerEntry], days: [UUID: BillDays]? = nil, answers: [BillAnswer] = [], plans: [EMIPlan] = [], hidden: Set<UUID> = []) -> Ledger {
        let accounts = Sample.accounts.map { account in
            var account = account
            account.billDays = (days ?? [card: self.days])[account.id]
            account.isHidden = hidden.contains(account.id)
            return account
        }
        return Ledger(accounts: accounts, groups: Sample.groups, entries: entries, plans: plans, billAnswers: answers)
    }

    func spend(_ day: Day, on card: UUID = Sample.soloCard) -> LedgerEntry { Sample.spend(1_000, from: card, day: day) }

    func due(_ due: Day, on day: Day, _ cards: [UUID]? = nil) -> Reminder {
        Reminder(about: .bills(cardIDs: cards ?? [card], due: due), day: day, hour: 9, minute: 0)
    }

    @Test func nothingUntilTurnedOn() {
        #expect(ledger([spend(Day(2026, 12, 1))]).reminders(ReminderSettings(), on: Sample.today, after: ten).isEmpty)
    }

    @Test func threeDaysBeforeAndOnTheDay() {
        let ledger = ledger([spend(Day(2026, 12, 1))]), due26 = Day(2026, 12, 26)
        #expect(ledger.reminders(bills, on: Day(2026, 12, 22), after: ten) == [due(due26, on: Sample.today), due(due26, on: due26)])
        // Nine o'clock has passed.
        #expect(ledger.reminders(bills, on: Sample.today, after: ten) == [due(due26, on: due26)])
        #expect(ledger.reminders(bills, on: Sample.today, after: 8 * 60).count == 2)
        #expect(ledger.reminders(bills, on: Sample.today, after: 9 * 60).count == 1)
        #expect(ledger.reminders(bills, on: Day(2026, 12, 27), after: 0).isEmpty)
    }

    @Test func otherChoices() {
        let ledger = ledger([spend(Day(2026, 12, 1))]), due26 = Day(2026, 12, 26), day = Day(2026, 12, 20)
        #expect(ledger.reminders(ReminderSettings(bills: true, daysBefore: 5, onDueDay: false), on: day, after: 0).map(\.day) == [Day(2026, 12, 21)])
        #expect(ledger.reminders(ReminderSettings(bills: true, daysBefore: 0), on: day, after: 0).map(\.day) == [due26])
        let late = ledger.reminders(ReminderSettings(bills: true, hour: 20, minute: 30), on: day, after: 0)
        #expect(late.map { [$0.hour, $0.minute] } == [[20, 30], [20, 30]])
        #expect(ledger.reminders(ReminderSettings(bills: true, daysBefore: 0, onDueDay: false), on: day, after: 0).isEmpty)
    }

    @Test func aPaidOrEmptyBillStaysQuiet() {
        let entries = [spend(Day(2026, 12, 1))]
        func count(_ ledger: Ledger) -> Int { ledger.reminders(bills, on: Day(2026, 12, 20), after: 0).count }
        #expect(count(ledger(entries)) == 2)
        #expect(count(ledger([])) == 0)
        #expect(count(ledger(entries + [Sample.transfer(1_000, from: Sample.bank, to: card, day: Day(2026, 12, 19))])) == 0)
        #expect(count(ledger(entries + [Sample.transfer(400, from: Sample.bank, to: card, day: Day(2026, 12, 19))])) == 2)
        #expect(count(ledger(entries, answers: [BillAnswer(cardID: card, month: Month(2026, 12), isPaid: true)])) == 0)
        #expect(count(ledger(entries, hidden: [card])) == 0)
        #expect(count(ledger(entries, days: [:])) == 0)
    }

    @Test func aChangedDueDayMovesThem() {
        let moved = ledger([spend(Day(2026, 12, 1))], answers: [BillAnswer(cardID: card, month: Month(2026, 12), dueDay: Day(2026, 12, 28))])
        #expect(moved.reminders(bills, on: Sample.today, after: ten).map(\.day) == [Day(2026, 12, 25), Day(2026, 12, 28)])
    }

    @Test func theNextTwoStatementsOnlyWithSomethingOnThem() {
        #expect(ledger([spend(Sample.today)]).reminders(bills, on: Sample.today, after: ten).map(\.day) == [Day(2027, 1, 23), Day(2027, 1, 26)])
        // Its instalments come by themselves, on the 15th of December, January, February and March.
        let plan = EMIPlan(cardID: card, purchasePrice: Money(rupees: 4_000), instalmentAmount: Money(rupees: 1_000), count: 4, firstDay: Day(2026, 12, 15),
                           purchaseDay: Day(2026, 12, 15), createdAt: Sample.at(9))
        let posted = plan.missingEntries(posted: [], through: Sample.today)
        #expect(ledger(posted, plans: [plan]).reminders(bills, on: Sample.today, after: ten).map(\.day)
            == [Day(2027, 1, 23), Day(2027, 1, 26), Day(2027, 2, 23), Day(2027, 2, 26)])
    }

    @Test func billsDueTogetherShareOne() {
        let entries = [spend(Day(2026, 12, 1)), spend(Day(2026, 12, 1), on: Sample.cardA), spend(Day(2026, 12, 1), on: Sample.cardB)]
        let other = BillDays(statement: 9, due: 29, since: Day(2026, 11, 1))
        let all = ledger(entries, days: [card: days, Sample.cardA: days, Sample.cardB: other]).reminders(bills, on: Sample.today, after: ten)
        // On the 26th one bill is due in three days, and two are due that day.
        #expect(all == [due(Day(2026, 12, 26), on: Day(2026, 12, 26), [card, Sample.cardA]), due(Day(2026, 12, 29), on: Day(2026, 12, 26), [Sample.cardB]),
                        due(Day(2026, 12, 29), on: Day(2026, 12, 29), [Sample.cardB])])
        #expect(Set(all.map(\.id)).count == 3)
    }

    @Test func checkingBalancesOnceAMonth() {
        let settings = ReminderSettings(balances: true, balanceDay: 31)
        let all = Sample.ledger().reminders(settings, on: Day(2026, 12, 31), after: ten)
        #expect(all.map(\.day) == [Day(2027, 1, 31), Day(2027, 2, 28), Day(2027, 3, 31)])
        #expect(all.allSatisfy { $0.about == .balances })
        #expect(Sample.ledger().reminders(settings, on: Day(2026, 12, 31), after: 0).first?.day == Day(2026, 12, 31))
        #expect(Ledger(accounts: []).reminders(settings, on: Sample.today, after: 0).isEmpty)
    }

    // MARK: Subscriptions

    let renewals = ReminderSettings(subscriptions: true)

    /// Paid from the bank account, first on `next`.
    func subscription(_ note: String, _ frequency: Frequency = .yearly, next: Day, full: Day? = nil) -> RepeatRule {
        RepeatRule(id: UUID(), createdAt: Sample.at(9), entry: EntryTemplate(kind: .expense, amount: Money(rupees: 99), accountID: Sample.bank, note: note), frequency: frequency, start: next,
                   doneThrough: Sample.today, subscription: Subscription(since: Day(2026, 1, 1), discount: full.map { Subscription.Discount(fullPrice: Money(rupees: 199), from: $0) }))
    }

    func ledger(_ rules: [RepeatRule], hidden: Bool = false) -> Ledger {
        Ledger(accounts: [Account(id: Sample.bank, name: "Main Bank", group: .bank, isHidden: hidden)], repeats: rules)
    }

    @Test func aWeekBeforeARenewalAndTheDayBefore() {
        let video = subscription("Video", next: Day(2027, 1, 10)), ledger = ledger([video])
        let all = ledger.reminders(renewals, on: Sample.today, after: ten)
        #expect(all.map(\.day) == [Day(2027, 1, 3), Day(2027, 1, 9)])
        #expect(all.allSatisfy { $0.about == .renewals(ruleIDs: [video.id], day: Day(2027, 1, 10)) } && Set(all.map(\.id)).count == 2)
        #expect(ledger.reminders(bills, on: Sample.today, after: ten).isEmpty)
        #expect(ledger.reminders(ReminderSettings(subscriptions: true, renewalDaysBefore: 3, dayBeforeRenewal: false), on: Sample.today, after: ten).map(\.day) == [Day(2027, 1, 7)])
        // Both on the same day is one.
        #expect(ledger.reminders(ReminderSettings(subscriptions: true, renewalDaysBefore: 1), on: Sample.today, after: ten).map(\.day) == [Day(2027, 1, 9)])
        #expect(self.ledger([video], hidden: true).reminders(renewals, on: Sample.today, after: ten).isEmpty)
    }

    @Test func aRenewalFarAwayIsPlannedToo() {
        let video = subscription("Video", next: Day(2027, 11, 10))
        #expect(ledger([video]).reminders(renewals, on: Sample.today, after: ten).map(\.day) == [Day(2027, 11, 3), Day(2027, 11, 9)])
    }

    @Test func aMonthlyOneIsPlannedTwoMonthsAhead() {
        let music = subscription("Music", .monthly, next: Day(2027, 1, 5))
        #expect(ledger([music]).reminders(renewals, on: Sample.today, after: ten).map(\.day)
            == [Day(2026, 12, 29), Day(2027, 1, 4), Day(2027, 1, 29), Day(2027, 2, 4)])
        // Nothing while it is cheap.
        let cheap = subscription("Music", .monthly, next: Day(2027, 1, 5), full: Day(2027, 4, 1))
        #expect(ledger([cheap]).reminders(renewals, on: Sample.today, after: ten).map(\.day) == [Day(2027, 3, 29), Day(2027, 4, 4)])
        // Halfway at the earliest, and never for one that comes every day.
        #expect(ledger([subscription("Box", .weekly, next: Day(2026, 12, 30))]).reminders(renewals, on: Sample.today, after: ten).prefix(2).map(\.day) == [Day(2026, 12, 27), Day(2026, 12, 29)])
        #expect(ledger([subscription("Milk", .daily, next: Day(2026, 12, 24))]).reminders(renewals, on: Sample.today, after: ten).isEmpty)
    }

    @Test func thoseThatRenewTogetherShareOne() {
        let day = Day(2027, 1, 10), rules = [subscription("Video", next: day), subscription("Cloud", next: day)]
        let all = ledger(rules).reminders(renewals, on: Sample.today, after: ten)
        #expect(all.map(\.about) == [.renewals(ruleIDs: rules.map(\.id), day: day), .renewals(ruleIDs: rules.map(\.id), day: day)])
    }

    @Test func anOrdinaryRepeatStaysQuiet() {
        var rent = subscription("Rent", .monthly, next: Day(2027, 1, 5))
        rent.subscription = nil
        #expect(ledger([rent]).reminders(renewals, on: Sample.today, after: ten).isEmpty)
    }

    @Test func onlyTheNearestSixty() {
        let cards = (1...28).map { Account(name: "Card \($0)", group: .creditCard, billDays: BillDays(statement: $0, due: $0, since: Day(2026, 1, 1))) }
        let entries = cards.flatMap { card in (0..<90).map { spend(Day(2026, 11, 1).adding(days: $0), on: card.id) } }
        let all = Ledger(accounts: cards, entries: entries).reminders(ReminderSettings(bills: true, balances: true), on: Sample.today, after: ten)
        #expect(all.count == 60)
        #expect(all.map(\.day) == all.map(\.day).sorted())
        #expect(all.contains { $0.about == .balances })
    }

    @Test func settingsSurviveSaving() throws {
        let settings = ReminderSettings(bills: true, daysBefore: 7, onDueDay: false, balances: true, balanceDay: 15, subscriptions: true, renewalDaysBefore: 5, dayBeforeRenewal: false, hour: 20, minute: 15)
        #expect(try JSONDecoder().decode(ReminderSettings.self, from: JSONEncoder().encode(settings)) == settings)
    }

    /// Otherwise an update would turn off the reminders people rely on.
    @Test func settingsOfTheVersionBeforeStay() throws {
        let old = #"{"bills":true,"daysBefore":5,"onDueDay":false,"balances":true,"balanceDay":31,"hour":8,"minute":30}"#
        #expect(try JSONDecoder().decode(ReminderSettings.self, from: Data(old.utf8))
            == ReminderSettings(bills: true, daysBefore: 5, onDueDay: false, balances: true, balanceDay: 31, hour: 8, minute: 30))
        #expect(try JSONDecoder().decode(ReminderSettings.self, from: Data("{}".utf8)) == ReminderSettings())
    }
}
