import Foundation
import MoneyCore
import Testing
@testable import MoneyStorage

@MainActor @Suite struct BillStoreTests {
    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)
    let december = Month(2026, 12)
    let bank = Account(name: "Main Bank", group: .bank)
    let card = Account(name: "Solo Card", group: .creditCard, creditLimit: Money(rupees: 100_000))

    func makeStore(url: URL? = nil) throws -> MoneyStore {
        try MoneyStore(container: MoneyStore.container(at: url), now: { [clock] in clock.now })
    }

    /// A card with ₹1,000 on the bill of 6 Dec.
    func fill(_ store: MoneyStore) throws {
        try store.save(bank, figure: Money(rupees: 50_000))
        try store.save(card, figure: Money(rupees: 90_000))
        try store.setBillDays(statement: 6, due: 26, cardID: card.id)
        try store.save(LedgerEntry(kind: .expense, day: Day(2026, 12, 1), createdAt: clock.now, amount: Money(rupees: 1_000), accountID: card.id))
    }

    func bill(_ store: MoneyStore) throws -> Bill { try #require(store.ledger.bills(of: card.id, on: store.today)).latest }

    @Test func daysAndAnswersAreThereAfterReopening() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "money.store")
        let answer = BillAnswer(cardID: card.id, month: december, amount: Money(rupees: 1_250, paise: 50), dueDay: Day(2026, 12, 28))
        do {
            let store = try makeStore(url: url)
            try fill(store)
            try store.save(answer)
        }
        let store = try makeStore(url: url)
        #expect(store.ledger.account(card.id)?.billDays == BillDays(statement: 6, due: 26, since: today))
        #expect(store.ledger.billAnswers == [answer])
        #expect(try bill(store).left == Money(rupees: 1_250, paise: 50))
    }

    @Test func theDayTheyWereFirstEnteredStays() throws {
        let store = try makeStore()
        try fill(store)
        clock.now = Day(2027, 1, 10).date()
        store.refreshToday()
        try store.setBillDays(statement: 8, due: 28, cardID: card.id)
        #expect(store.ledger.account(card.id)?.billDays == BillDays(statement: 8, due: 28, since: today))
        // The card's own form can't change it either.
        var edited = try #require(store.ledger.account(card.id))
        edited.name = "Blue Card"
        edited.billDays = BillDays(statement: 9, due: 29, since: Day(2020, 1, 1))
        try store.save(edited, figure: nil)
        #expect(store.ledger.account(card.id)?.billDays == BillDays(statement: 9, due: 29, since: today))
        // Taken away and entered again is a new start.
        try store.removeBillDays(cardID: card.id)
        #expect(store.ledger.account(card.id)?.billDays == nil)
        try store.setBillDays(statement: 9, due: 29, cardID: card.id)
        #expect(store.ledger.account(card.id)?.billDays?.since == Day(2027, 1, 10))
    }

    @Test func aNewCardCanStartWithItsDays() throws {
        let store = try makeStore()
        var new = card
        new.billDays = BillDays(statement: 6, due: 26, since: Day(2020, 1, 1))
        try store.save(new, figure: Money(rupees: 90_000))
        #expect(store.ledger.account(card.id)?.billDays == BillDays(statement: 6, due: 26, since: today))
    }

    @Test func markingAsPaidCanBeUndone() throws {
        let store = try makeStore()
        try fill(store)
        let balance = store.ledger.balance(of: bank.id, on: today), line = store.ledger.creditLine(.account(card.id), on: today)
        var undo = store.undo(of: try bill(store))
        var answer = try bill(store).currentAnswer
        answer.isPaid = true
        try store.save(answer)
        #expect(try bill(store).status == .paid)
        #expect(store.ledger.balance(of: bank.id, on: today) == balance && store.ledger.creditLine(.account(card.id), on: today) == line)
        try store.send(undo)
        #expect(try bill(store).status == .due && store.ledger.billAnswers.isEmpty)

        // An answer from before comes back.
        try store.save(BillAnswer(cardID: card.id, month: december, amount: Money(rupees: 1_100)))
        undo = store.undo(of: try bill(store))
        answer = try bill(store).currentAnswer
        answer.isPaid = true
        try store.save(answer)
        #expect(store.ledger.billAnswers.count == 1)
        try store.send(undo)
        #expect(try bill(store).left == Money(rupees: 1_100))
    }

    @Test func aPaymentCanCloseTheBill() throws {
        let store = try makeStore()
        try fill(store)
        let bill = try bill(store)
        func payment(_ rupees: Int64) throws -> LedgerEntry {
            try store.billPayment(from: bank.id, to: card.id, amount: Money(rupees: rupees), day: today, isInFromFigure: false, isInCardFigure: false)
        }
        try store.save(payment(400), closing: nil)
        #expect(try self.bill(store).left == Money(rupees: 600))
        // The bank's bill was a little lower than the app's.
        try store.save(payment(590), closing: bill)
        #expect(try self.bill(store).status == .paid)
        #expect(store.ledger.entries.count == 3 && store.ledger.balance(of: bank.id, on: today) == Money(rupees: 49_010))
    }

    /// The bank can owe the user, after a refund or an early payment.
    @Test func anAmountBelowZeroIsKept() throws {
        let store = try makeStore()
        try fill(store)
        let line = store.ledger.creditLine(.account(card.id), on: today), undo = store.undo(of: try bill(store))
        try store.save(BillAnswer(cardID: card.id, month: december, amount: Money(rupees: -500, paise: -50)))
        #expect(try bill(store).amount == Money(paise: -500_50) && bill(store).status == .nothing)
        // Only the bill changes, not what is left on the card.
        #expect(store.ledger.creditLine(.account(card.id), on: today) == line)
        let copy = try makeStore()
        try copy.restore(Backup(data: store.backup().data()))
        #expect(try bill(copy) == bill(store))
        try store.send(undo)
        #expect(try bill(store).left == Money(rupees: 1_000))
        try store.save(BillAnswer(cardID: card.id, month: december, amount: .zero))
        #expect(try bill(store).status == .nothing)
    }

    @Test func deletingACardTakesItsAnswers() throws {
        let store = try makeStore()
        try store.save(card, figure: nil)
        try store.setBillDays(statement: 6, due: 26, cardID: card.id)
        try store.save(BillAnswer(cardID: card.id, month: december, isPaid: true))
        try store.delete(accountID: card.id)
        #expect(store.ledger.billAnswers.isEmpty)
    }

    // MARK: Backup

    @Test func aBackupKeepsDaysAndAnswers() throws {
        let store = try makeStore()
        try fill(store)
        try store.save(BillAnswer(cardID: card.id, month: december, amount: Money(rupees: 1_250), dueDay: Day(2026, 12, 28), isPaid: true))
        try store.save(BillAnswer(cardID: card.id, month: december.previous, isPaid: true))
        let copy = try makeStore()
        // Something of its own that has to go.
        try copy.save(Account(id: card.id, name: "Old", group: .creditCard), figure: nil)
        try copy.save(BillAnswer(cardID: card.id, month: Month(2026, 1), isPaid: true))
        try copy.restore(Backup(data: store.backup().data()))
        #expect(copy.backup() == store.backup())
        #expect(copy.ledger.account(card.id)?.billDays == BillDays(statement: 6, due: 26, since: today))
        #expect(copy.ledger.billAnswers.count == 2 && copy.ledger.bills(on: today) == store.ledger.bills(on: today))
    }

    /// The second version of the file, with the days and an answer added later.
    nonisolated static let withBills = BackupTests.withPlan
        .replacingOccurrences(of: #""limitGroupID":"3333"#, with: #""statementDay":6,"dueDay":26,"billsSince":20261101,"limitGroupID":"3333"#)
        .replacingOccurrences(of: #""rewards":"#, with: #""bills":[{"cardID":"22222222-2222-2222-2222-222222222222","month":202612,"amount":125000,"dueDay":20261228,"isPaid":false}],"rewards":"#)

    @Test func aFileWithBillsOpens() throws {
        let backup = try Backup(data: Data(Self.withBills.utf8))
        #expect(backup.accounts.last?.billDays == BillDays(statement: 6, due: 26, since: Day(2026, 11, 1)))
        #expect(backup.billAnswers.map(\.amount) == [Money(rupees: 1_250)] && backup.billAnswers.map(\.dueDay) == [Day(2026, 12, 28)])
        let older = try Backup(data: Data(BackupTests.withPlan.utf8))
        #expect(older.billAnswers.isEmpty && older.accounts.allSatisfy { $0.billDays == nil })
    }

    @Test(arguments: [("\"statementDay\":6", "\"statementDay\":32"), ("\"dueDay\":26", "\"dueDay\":0"), ("\"billsSince\":20261101,", ""),
                      ("\"month\":202612,\"amount\":125000", "\"month\":202613,\"amount\":125000"), ("\"dueDay\":20261228", "\"dueDay\":20261232"),
                      ("\"bills\":[{\"cardID\":\"2222", "\"bills\":[{\"cardID\":\"9222")])
    func aBadBillIsRefused(text: String, bad: String) throws {
        let file = Self.withBills.replacingOccurrences(of: text, with: bad)
        #expect(file != Self.withBills)
        #expect(throws: BackupError.damaged) { try Backup(data: Data(file.utf8)) }
    }
}
