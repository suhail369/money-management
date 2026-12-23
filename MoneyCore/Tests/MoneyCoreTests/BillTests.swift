import Foundation
import Testing
@testable import MoneyCore

/// Today is 23 Dec 2026. The card's statement comes on the 6th and is due on the 26th.
@Suite struct BillTests {
    let card = Sample.soloCard
    let days = BillDays(statement: 6, due: 26, since: Day(2026, 11, 1))

    func ledger(_ entries: [LedgerEntry] = [], days: [UUID: BillDays]? = nil, answers: [BillAnswer] = [], plans: [EMIPlan] = [],
                changing: (inout [Account]) -> Void = { _ in }) -> Ledger {
        var accounts = Sample.accounts
        for index in accounts.indices { accounts[index].billDays = (days ?? [card: self.days])[accounts[index].id] }
        changing(&accounts)
        return Ledger(accounts: accounts, groups: Sample.groups, entries: entries, plans: plans, billAnswers: answers)
    }

    func bills(_ entries: [LedgerEntry] = [], days: BillDays? = nil, answers: [BillAnswer] = [], on day: Day = Sample.today) throws -> CardBills {
        try #require(ledger(entries, days: [card: days ?? self.days], answers: answers).bills(of: card, on: day))
    }

    func entry(_ kind: EntryKind, _ rupees: Int64, _ day: Day, from: UUID? = nil, to: UUID? = nil, fee: Int64 = 0, emi: EMILink? = nil) -> LedgerEntry {
        LedgerEntry(kind: kind, day: day, createdAt: Sample.at(9), amount: Money(rupees: rupees), fee: Money(rupees: fee), accountID: from ?? card,
                    toAccountID: to, emi: emi)
    }

    func spend(_ rupees: Int64, _ day: Day) -> LedgerEntry { entry(.expense, rupees, day) }
    func pay(_ rupees: Int64, _ day: Day) -> LedgerEntry { entry(.transfer, rupees, day, from: Sample.bank, to: card) }

    let december = Month(2026, 12)

    // MARK: Days

    @Test func aShortMonthUsesItsLastDay() {
        let last = BillDays(statement: 31, due: 18, since: Sample.today)
        #expect(last.statementDay(in: Month(2027, 2)) == Day(2027, 2, 28))
        #expect(last.statementDay(in: Month(2028, 2)) == Day(2028, 2, 29))
        #expect(last.statementDay(in: Month(2027, 4)) == Day(2027, 4, 30))
        #expect(last.statementDay(in: Month(2027, 5)) == Day(2027, 5, 31))
        #expect(BillDays(statement: 10, due: 30, since: Sample.today).dueDay(in: Month(2027, 2)) == Day(2027, 2, 28))
    }

    @Test func aDueDayBeforeTheStatementIsInTheNextMonth() {
        #expect(days.dueDay(in: december) == Day(2026, 12, 26))
        #expect(BillDays(statement: 20, due: 8, since: Sample.today).dueDay(in: december) == Day(2027, 1, 8))
        #expect(BillDays(statement: 5, due: 5, since: Sample.today).dueDay(in: december) == Day(2027, 1, 5))
        #expect(BillDays(statement: 31, due: 30, since: Sample.today).dueDay(in: Month(2027, 1)) == Day(2027, 2, 28))
    }

    @Test func aStatementIsOutFromItsOwnDay() throws {
        let now = try bills()
        #expect((now.latest.firstDay, now.latest.statementDay, now.latest.dueDay) == (Day(2026, 11, 7), Day(2026, 12, 6), Day(2026, 12, 26)))
        #expect((now.next.firstDay, now.next.statementDay, now.next.dueDay) == (Day(2026, 12, 7), Day(2027, 1, 6), Day(2027, 1, 26)))
        #expect(try bills(on: Day(2027, 1, 5)).latest.statementDay == Day(2026, 12, 6))
        #expect(try bills(on: Day(2027, 1, 6)).latest.statementDay == Day(2027, 1, 6))
    }

    @Test func everyDayIsInExactlyOneBill() throws {
        for statement in [1, 15, 28, 29, 30, 31] {
            let days = BillDays(statement: statement, due: 10, since: Day(2026, 1, 1))
            for month in 0..<26 {
                let now = try bills(days: days, on: days.statementDay(in: december.adding(month)))
                #expect(now.latest.month == december.adding(month) && now.next.firstDay == now.latest.statementDay.adding(days: 1))
            }
        }
    }

    // MARK: Amount

    @Test func aBillCountsWhatIsOwedForItsDays() throws {
        let plan = EMIPlan(cardID: card, purchasePrice: Money(rupees: 6_000), instalmentAmount: Money(rupees: 1_000), count: 6, firstDay: Day(2026, 11, 20),
                           purchaseDay: Day(2026, 11, 20), createdAt: Sample.at(9))
        let entries = [spend(900, Day(2026, 11, 6)), spend(100, Day(2026, 11, 7)), spend(200, Day(2026, 12, 6)), spend(5_000, Day(2026, 12, 7)),
                       entry(.refund, 50, Day(2026, 11, 30)), entry(.income, 10, Day(2026, 11, 30)), entry(.expense, 1_000, Day(2026, 11, 20), emi: EMILink(planID: plan.id, number: 1)),
                       entry(.transfer, 500, Day(2026, 12, 1), to: Sample.bank, fee: 15), pay(3_000, Day(2026, 11, 25)),
                       entry(.expense, 777, Day(2026, 12, 1), from: Sample.cardA)]
        let ledger = ledger(entries, plans: [plan])
        let bill = try #require(ledger.bills(of: card, on: Sample.today)).latest
        #expect(bill.counted == Money(rupees: 100 + 200 - 50 - 10 + 1_000 + 515))
        #expect(bill.status == .due && bill.left == bill.counted)
        let listed = ledger.entries(in: bill)
        #expect(listed.map(\.day) == listed.map(\.day).sorted(by: >) && listed.count == 6)
    }

    @Test func theFullPriceOfSomethingOnEMIIsNotOnTheBill() throws {
        let plan = EMIPlan(cardID: card, purchasePrice: Money(rupees: 6_000), instalmentAmount: Money(rupees: 1_000), count: 6, firstDay: Day(2026, 11, 20),
                           purchaseDay: Day(2026, 11, 20), createdAt: Sample.at(9))
        let instalment = entry(.expense, 1_000, Day(2026, 11, 20), emi: EMILink(planID: plan.id, number: 1))
        let ledger = ledger([entry(.expense, 6_000, Day(2026, 11, 20), emi: EMILink(planID: plan.id, number: 0)), instalment], plans: [plan])
        let bill = try #require(ledger.bills(of: card, on: Sample.today)).latest
        #expect(bill.counted == Money(rupees: 1_000))
        #expect(ledger.entries(in: bill).map(\.id) == [instalment.id])
    }

    @Test func theNextBillStopsAtToday() throws {
        let now = try bills([spend(100, Day(2026, 12, 7)), spend(200, Sample.today), spend(400, Day(2026, 12, 24))])
        #expect(now.next.counted == Money(rupees: 300))
        #expect(now.latest.counted == .zero && now.latest.status == .nothing)
        #expect(ledger([spend(400, Day(2026, 12, 24))]).entries(in: now.next).isEmpty)
    }

    @Test func cardsOnOneLimitHaveTheirOwnBills() {
        let entries = [entry(.expense, 300, Day(2026, 12, 1), from: Sample.cardA), entry(.expense, 40, Day(2026, 12, 1), from: Sample.cardB)]
        let all = ledger(entries, days: [Sample.cardA: days, Sample.cardB: days]).bills(on: Sample.today)
        #expect(all.map(\.card.id) == [Sample.cardA, Sample.cardB])
        #expect(all.map(\.latest.counted) == [Money(rupees: 300), Money(rupees: 40)])
    }

    @Test func moreRefundedThanSpentIsNothingToPay() throws {
        let bill = try bills([spend(100, Day(2026, 12, 1)), entry(.refund, 400, Day(2026, 12, 2))]).latest
        #expect(bill.status == .nothing && bill.left == .zero)
    }

    // MARK: Paying

    @Test func paymentsAfterTheStatementPayIt() throws {
        let spent = spend(1_000, Day(2026, 12, 1))
        let part = try bills([spent, pay(400, Day(2026, 12, 10))]).latest
        #expect(part.status == .due && part.left == Money(rupees: 600))
        let all = try bills([spent, pay(400, Day(2026, 12, 10)), pay(600, Day(2026, 12, 18))]).latest
        #expect(all.status == .paid && all.left == .zero && all.paidOn == Day(2026, 12, 18))
    }

    @Test func aPaymentOnTheStatementDayIsForTheNewBill() throws {
        let entries = [spend(700, Day(2026, 11, 1)), spend(1_000, Day(2026, 12, 1)), pay(1_000, Day(2026, 12, 6))]
        let now = try bills(entries)
        #expect(now.latest.status == .paid)
        #expect(now.before?.left == Money(rupees: 700))
        #expect(try bills(entries + [pay(1, Day(2026, 12, 5))]).latest.payments == Money(rupees: 1_000))
    }

    @Test func aPaymentStillToComeOrARefundDoesNotPay() throws {
        let entries = [spend(1_000, Day(2026, 12, 1)), pay(1_000, Day(2026, 12, 24)), entry(.refund, 300, Day(2026, 12, 10))]
        #expect(try bills(entries).latest.left == Money(rupees: 1_000))
        #expect(try bills(entries, on: Day(2026, 12, 24)).latest.status == .paid)
    }

    @Test func whatTheBankSaysWins() throws {
        let entries = [spend(1_000, Day(2026, 12, 1)), pay(1_000, Day(2026, 12, 10))]
        let bill = try bills(entries, answers: [BillAnswer(cardID: card, month: december, amount: Money(rupees: 1_250), dueDay: Day(2026, 12, 28))]).latest
        #expect(bill.amount == Money(rupees: 1_250) && bill.counted == Money(rupees: 1_000))
        #expect(bill.left == Money(rupees: 250) && bill.dueDay == Day(2026, 12, 28))
        #expect(try bills(entries, answers: [BillAnswer(cardID: card, month: december, amount: .zero)]).latest.status == .nothing)
        // An answer about another month or card changes nothing here.
        let others = [BillAnswer(cardID: card, month: december.next, isPaid: true), BillAnswer(cardID: Sample.cardA, month: december, isPaid: true)]
        #expect(try bills([entries[0]], answers: others).latest.status == .due)
    }

    /// After a refund, or paying more or earlier than asked, the bank owes the user.
    @Test func aStatementBelowZeroIsNothingToPay() throws {
        let entries = [spend(1_000, Day(2026, 12, 1)), spend(300, Day(2026, 12, 8))], minus = BillAnswer(cardID: card, month: december, amount: Money(rupees: -500))
        let ledger = ledger(entries, answers: [minus]), bills = ledger.bills(on: Sample.today)
        let bill = try #require(bills.first).latest
        #expect(bill.status == .nothing && bill.amount == Money(rupees: -500) && bill.left == .zero && bill.isTyped)
        #expect(bills.toPay.isEmpty && bills.leftToPay == .zero)
        // The next one is counted as always, and nothing is asked about this one.
        let january = try #require(ledger.bills(of: card, on: Day(2027, 1, 6)))
        #expect(january.latest.left == Money(rupees: 300) && january.before == nil)
        let due = ledger.reminders(ReminderSettings(bills: true), on: Sample.today, after: 10 * 60)
        #expect(!due.isEmpty && due.allSatisfy { $0.about == .bills(cardIDs: [card], due: Day(2027, 1, 26)) })
    }

    @Test func aStatementBelowZeroIsNotPaidEither() throws {
        let spent = [spend(1_000, Day(2026, 12, 1)), pay(1_000, Day(2026, 12, 10))]
        let bill = try bills(spent, answers: [BillAnswer(cardID: card, month: december, amount: Money(rupees: -500), isPaid: true)]).latest
        #expect(bill.status == .nothing && bill.paidOn == nil)
    }

    @Test func aBillCanBeMarkedAsPaid() throws {
        let bill = try bills([spend(1_000, Day(2026, 12, 1))], answers: [BillAnswer(cardID: card, month: december, isPaid: true)]).latest
        #expect(bill.status == .paid && bill.left == .zero && bill.paidOn == nil)
    }

    @Test func oneAnswerPerCardAndMonth() {
        let answer = BillAnswer(cardID: card, month: december)
        #expect(answer.id == BillAnswer(cardID: card, month: december, amount: Money(rupees: 5), isPaid: true).id)
        #expect(answer.id != BillAnswer(cardID: card, month: december.next).id)
        #expect(answer.id != BillAnswer(cardID: Sample.cardA, month: december).id)
    }

    // MARK: Earlier bills

    @Test func anUnpaidEarlierBillIsAskedAbout() throws {
        let entries = [spend(700, Day(2026, 11, 1)), spend(1_000, Day(2026, 12, 1))]
        let now = try bills(entries)
        #expect(now.before?.left == Money(rupees: 700) && now.before?.month == Month(2026, 11))
        // It is only asked, never added.
        #expect(now.latest.left == Money(rupees: 1_000))
        #expect(try bills(entries + [pay(700, Day(2026, 11, 20))]).before == nil)
        #expect(try bills(entries, answers: [BillAnswer(cardID: card, month: Month(2026, 11), isPaid: true)]).before == nil)
        #expect(try bills(entries, answers: [BillAnswer(cardID: card, month: december, amount: Money(rupees: 1_700))]).before == nil)
        #expect(try bills(entries, answers: [BillAnswer(cardID: card, month: december, isPaid: true)]).before == nil)
    }

    @Test func billsBeforeTheDaysWereEnteredAreLeftAlone() throws {
        let entries = [spend(700, Day(2026, 11, 1)), spend(1_000, Day(2026, 12, 1))]
        // Entered after the latest statement, so the one before was never shown.
        let now = try bills(entries, days: BillDays(statement: 6, due: 26, since: Sample.today))
        #expect(now.before == nil && now.latest.status == .due)
    }

    @Test func aBillThatWasDueBeforeTheDaysWereEnteredCountsAsPaid() throws {
        let entered = BillDays(statement: 28, due: 15, since: Sample.today)
        let entries = [spend(1_000, Day(2026, 11, 20))]
        #expect(try bills(entries, days: entered).latest.status == .paid)
        // Due today is not too late yet.
        #expect(try bills(entries, days: BillDays(statement: 28, due: 23, since: Sample.today)).latest.status == .due)
        // Unless the user says it isn't.
        #expect(try bills(entries, days: entered, answers: [BillAnswer(cardID: card, month: Month(2026, 11))]).latest.status == .due)
    }

    // MARK: All cards

    @Test func onlyCardsInUseWithTheirDaysHaveBills() {
        let all: [UUID: BillDays] = [Sample.soloCard: days, Sample.cardA: days, Sample.bank: days]
        #expect(ledger(days: all).bills(on: Sample.today).map(\.card.id) == [Sample.soloCard, Sample.cardA])
        let hidden = ledger(days: all) { accounts in accounts[accounts.firstIndex { $0.id == Sample.soloCard }!].isHidden = true }
        #expect(hidden.bills(on: Sample.today).map(\.card.id) == [Sample.cardA])
        #expect(ledger(days: [:]).bills(on: Sample.today).isEmpty)
        #expect(ledger(days: [:]).bills(of: card, on: Sample.today) == nil)
    }

    @Test func theFirstToPayComesFirstAndFamilyStaysOutOfTheTotal() {
        let spent = Day(2026, 11, 20)
        let entries = [spend(100, spent), entry(.expense, 200, spent, from: Sample.cardA), entry(.expense, 400, spent, from: Sample.cardB)]
        let all = ledger(entries, days: [card: days, Sample.cardA: BillDays(statement: 2, due: 22, since: Day(2026, 11, 1)), Sample.cardB: days, Sample.cardC: days]) { accounts in
            accounts[accounts.firstIndex { $0.id == Sample.cardB }!].owner = .family
        }.bills(on: Sample.today)
        #expect(all.toPay.map(\.card.id) == [Sample.cardA, Sample.cardB, card])
        #expect(all.toPay.map { $0.latest.daysLeft(on: Sample.today) } == [-1, 3, 3])
        #expect(all.leftToPay == Money(rupees: 300))
    }
}
