import Foundation
import MoneyCore
import Testing
@testable import MoneyStorage

/// The Undo button stays for a few seconds. Meanwhile the account or category it needs can be deleted.
@MainActor @Suite struct LateUndoTests {
    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)
    let bank = Account(name: "Main Bank", group: .bank), cash = Account(name: "Cash", group: .cash)
    let card = Account(name: "Solo Card", group: .creditCard, creditLimit: Money(rupees: 100_000))
    let food = MoneyCategory(name: "Food")

    func makeStore() throws -> MoneyStore {
        let store = try MoneyStore(container: MoneyStore.container(at: nil), now: { [clock] in clock.now })
        for account in [bank, cash, card] { try store.save(account, figure: nil) }
        try store.save(food)
        return store
    }

    func draft(_ account: Account, _ kind: EntryKind = .expense) -> EntryDraft {
        var draft = EntryDraft(kind: kind, day: today)
        (draft.amount, draft.accountID, draft.categoryID) = (Money(rupees: 1_200), account.id, kind == .transfer ? nil : food.id)
        return draft
    }

    /// Nothing came back, and the app can still be backed up.
    func expectRefused(_ store: MoneyStore, _ undo: Undo) throws {
        #expect(throws: StoreError.accountGone) { try store.send(undo) }
        #expect(store.ledger.activity.isEmpty && store.ledger.repeats.isEmpty && store.ledger.billAnswers.isEmpty)
        #expect(try Backup(data: store.backup().data()) == store.backup())
    }

    @Test func anEntryStaysDeletedWithoutItsAccount() throws {
        let store = try makeStore(), draft = draft(bank)
        try store.save(store.entry(from: draft))
        let undo = store.undo(of: draft.id)
        try store.delete(entryID: draft.id)
        try store.delete(accountID: bank.id)
        try expectRefused(store, undo)
    }

    @Test func aTransferNeedsBothAccounts() throws {
        let store = try makeStore()
        var draft = draft(bank, .transfer)
        draft.toAccountID = cash.id
        try store.save(store.entry(from: draft))
        let undo = store.undo(of: draft.id)
        try store.delete(entryID: draft.id)
        try store.delete(accountID: cash.id)
        try expectRefused(store, undo)
    }

    @Test func anEMIStaysDeletedWithoutItsCard() throws {
        let store = try makeStore()
        var draft = draft(card)
        draft.emi = EMITerms(count: 6, firstDay: today)
        try store.save(store.plan(from: draft))
        let undo = store.undo(of: draft.id)
        try store.delete(entryID: draft.id)
        try store.delete(accountID: card.id)
        try expectRefused(store, undo)
    }

    @Test func aRepeatStaysStoppedWithoutItsAccount() throws {
        let store = try makeStore(), draft = draft(bank)
        try store.save(store.entry(from: draft), repeating: RepeatTerms(.monthly))
        try store.delete(entryID: draft.id)
        let undo = store.undo(ofRepeat: draft.id)
        try store.stopRepeat(draft.id)
        try store.delete(accountID: bank.id)
        try expectRefused(store, undo)
    }

    @Test func aBillStaysAwayWithoutItsCard() throws {
        let store = try makeStore()
        try store.setBillDays(statement: 6, due: 26, cardID: card.id)
        try store.save(BillAnswer(cardID: card.id, month: today.inMonth, isPaid: true))
        let undo = store.undo(of: try #require(store.ledger.bills(of: card.id, on: today)).latest)
        try store.delete(accountID: card.id)
        try expectRefused(store, undo)
    }

    /// It would never be shown, so nobody could take it away again.
    @Test func aStarStaysAwayWithoutItsAccount() throws {
        let store = try makeStore(), star = Star(addedAt: clock.now, entry: EntryTemplate(kind: .expense, amount: Money(rupees: 20), accountID: bank.id))
        try store.save(star)
        try store.unstar(star.id)
        try store.delete(accountID: bank.id)
        #expect(throws: StoreError.accountGone) { try store.save(star) }
        #expect(store.stars.isEmpty)
    }

    /// Losing the entry would be worse than losing its category.
    @Test func withoutItsCategoryItComesBackWithNone() throws {
        let store = try makeStore(), entry = draft(bank)
        var emi = draft(card), rent = draft(cash)
        emi.emi = EMITerms(count: 6, firstDay: today)
        rent.note = "Rent"
        try store.save(store.entry(from: entry))
        try store.save(store.plan(from: emi))
        try store.save(store.entry(from: rent), repeating: RepeatTerms(.monthly))
        let undos = [store.undo(of: entry.id), store.undo(of: emi.id), store.undo(of: rent.id), store.undo(ofRepeat: rent.id)]
        for id in [entry.id, emi.id, rent.id] { try store.delete(entryID: id) }
        try store.stopRepeat(rent.id)
        try store.delete(categoryID: food.id)

        for undo in undos { try store.send(undo) }
        #expect(store.ledger.activity.count == 4 && store.ledger.activity.allSatisfy { $0.categoryID == nil })
        #expect(store.ledger.plans.map(\.categoryID) == [nil])
        #expect(store.ledger.repeats.map(\.entry.categoryID) == [nil])
        #expect(try Backup(data: store.backup().data()) == store.backup())
    }

    /// An instalment that came back alone is the same one when its EMI comes back too.
    @Test func anInstalmentIsNeverThereTwice() throws {
        let store = try makeStore()
        var draft = draft(card)
        draft.emi = EMITerms(count: 6, firstDay: today)
        try store.save(store.plan(from: draft))
        let instalment = try #require(store.ledger.entries.first), undoInstalment = store.undo(of: instalment.id), undoPlan = store.undo(of: draft.id)
        try store.delete(entryID: draft.id)
        try store.send(undoInstalment)
        #expect(store.ledger.entries.map(\.emi) == [nil])
        try store.send(undoPlan)
        #expect(store.ledger.entries == [instalment] && store.ledger.plans.count == 1)
    }
}
