import Foundation
import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

@MainActor @Suite struct EntryStoreTests {
    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)
    let bank = Account(name: "Main Bank", group: .bank), savings = Account(name: "Second Bank", group: .savings)
    let food = MoneyCategory(name: "Food"), salary = MoneyCategory(name: "Salary", kind: .income)

    /// Two confirmed accounts and two categories, one minute after confirming.
    func makeStore(container: ModelContainer? = nil) throws -> MoneyStore {
        let store = try MoneyStore(container: container ?? MoneyStore.container(at: nil), now: { [clock] in clock.now })
        try store.save(bank, figure: Money(rupees: 10_000))
        try store.save(savings, figure: Money(rupees: 5_000))
        try store.save(food)
        try store.save(salary)
        clock.now += 60
        return store
    }

    /// What is on disk, read afresh.
    func stored(_ container: ModelContainer) throws -> [LedgerEntry] {
        try MoneyStore(container: container, now: { [clock] in clock.now }).ledger.entries
    }

    func draft(_ rupees: Int64, _ kind: EntryKind = .expense, day: Day? = nil) -> EntryDraft {
        var draft = EntryDraft(kind: kind, day: day ?? today)
        (draft.amount, draft.accountID) = (Money(rupees: rupees), bank.id)
        return draft
    }

    @Test func everythingTypedIsStored() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        var draft = draft(250)
        (draft.categoryID, draft.note, draft.details) = (food.id, "  Lunch ", " With the team\n")
        try store.save(store.entry(from: draft))

        let saved = try #require(stored(container).first)
        #expect(saved.id == draft.id && saved.kind == .expense && saved.day == today && saved.createdAt == clock.now)
        #expect(saved.amount == Money(rupees: 250) && saved.accountID == bank.id && saved.categoryID == food.id)
        #expect(saved.note == "Lunch" && saved.details == "With the team")
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 9_750))
        #expect(store.ledger.spending(in: today.inMonth).byCategory == [food.id: Money(rupees: 250)])
    }

    @Test func eachKindMovesMoneyItsOwnWay() throws {
        let store = try makeStore()
        var income = draft(900, .income), refund = draft(100, .refund), transfer = draft(500, .transfer)
        income.categoryID = salary.id
        refund.categoryID = food.id
        (transfer.toAccountID, transfer.fee) = (savings.id, Money(rupees: 5))
        for draft in [income, refund, transfer] { try store.save(store.entry(from: draft)) }
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 10_495))
        #expect(store.ledger.balance(of: savings.id, on: today) == Money(rupees: 5_500))
        #expect(store.ledger.spending(in: today.inMonth).total == Money(rupees: -95))
        #expect(store.ledger.income(in: today.inMonth) == Money(rupees: 900))
    }

    @Test func refusesWhatWouldBeWrong() throws {
        let store = try makeStore()
        #expect(throws: StoreError.amountMissing) { try store.entry(from: draft(0)) }
        #expect(throws: StoreError.amountMissing) { try store.entry(from: draft(-5)) }
        var nowhere = draft(5)
        nowhere.accountID = nil
        #expect(throws: StoreError.accountMissing) { try store.entry(from: nowhere) }
        nowhere.accountID = UUID()
        #expect(throws: StoreError.accountMissing) { try store.entry(from: nowhere) }
        var transfer = draft(5, .transfer)
        #expect(throws: StoreError.accountMissing) { try store.entry(from: transfer) }
        transfer.toAccountID = bank.id
        #expect(throws: StoreError.sameAccount) { try store.entry(from: transfer) }
        var wrong = draft(5)
        wrong.categoryID = salary.id
        #expect(throws: StoreError.categoryNotAllowed) { try store.entry(from: wrong) }
        wrong.categoryID = UUID()
        #expect(throws: StoreError.categoryNotAllowed) { try store.entry(from: wrong) }
    }

    @Test func leftoversFromAnotherKindAreDropped() throws {
        let store = try makeStore()
        var expense = draft(5)
        (expense.toAccountID, expense.fee, expense.isInToFigure) = (savings.id, Money(rupees: 2), true)
        let entry = try store.entry(from: expense)
        #expect(entry.toAccountID == nil && entry.fee == .zero && entry.toChoice == nil)
        var transfer = draft(5, .transfer)
        (transfer.toAccountID, transfer.categoryID) = (savings.id, food.id)
        #expect(try store.entry(from: transfer).categoryID == nil)
    }

    @Test func sameDayEntryFollowsTheTick() throws {
        let store = try makeStore()
        var ticked = draft(300)
        ticked.isInFromFigure = true
        try store.save(store.entry(from: ticked))
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 10_000))
        #expect(store.ledger.spending(in: today.inMonth).total == Money(rupees: 300))
    }

    @Test func editingReplacesTheEntryAndCanBeUndone() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        try store.save(store.entry(from: draft(300)))
        let old = try #require(store.ledger.entries.first)
        clock.now += 600

        var edit = store.ledger.draft(editing: old)
        (edit.amount, edit.accountID, edit.note) = (Money(rupees: 450), savings.id, "Dinner")
        try store.save(store.entry(from: edit))
        #expect(store.ledger.entries.count == 1)
        #expect(store.ledger.entries.first?.createdAt == old.createdAt)
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 10_000))
        #expect(store.ledger.balance(of: savings.id, on: today) == Money(rupees: 4_550))
        #expect(try stored(container) == store.ledger.entries)

        try store.save(old)
        #expect(store.ledger.entries == [old])
        #expect(try stored(container) == [old])
    }

    /// Fixing a note must never move a balance.
    @Test func editingOnlyTheNoteLeavesEveryBalanceAlone() throws {
        let store = try makeStore()
        try store.save(store.entry(from: draft(300, day: Day(2026, 12, 22))))
        try store.save(store.entry(from: draft(200)))
        clock.now += 60
        // The bank hasn't processed the older one. The other is in the new figure.
        let older = try #require(store.ledger.reviewItems(for: .account(bank.id), on: today).first { $0.entry.day != today })
        try store.confirm(.account(bank.id), amount: Money(rupees: 9_000), pending: [older.id])
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 8_700))
        for entry in store.ledger.entries {
            var edit = store.ledger.draft(editing: entry)
            edit.note = "Fixed"
            try store.save(store.entry(from: edit))
        }
        #expect(store.ledger.entries.map(\.note) == ["Fixed", "Fixed"])
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 8_700))
        #expect(store.ledger.reviewItems(for: .account(bank.id), on: today).filter(\.wasPending).count == 1)
    }

    @Test func movingAnOldEntryAfterTheFigureMakesItCount() throws {
        let store = try makeStore()
        try store.save(store.entry(from: draft(300, day: Day(2026, 12, 22))))
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 10_000))
        var edit = store.ledger.draft(editing: try #require(store.ledger.entries.first))
        (edit.day, edit.isInFromFigure) = (today, false)
        try store.save(store.entry(from: edit))
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 9_700))
    }
}
