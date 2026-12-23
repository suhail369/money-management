import Foundation
import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

@MainActor @Suite struct RemovingAccountsStoreTests {
    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)
    let bank = Account(name: "Main Bank", group: .bank)
    let red = Account(name: "Red Card", group: .creditCard, creditLimit: Money(rupees: 50_000)), blue = Account(name: "Blue Card", group: .creditCard, creditLimit: Money(rupees: 80_000))
    let food = MoneyCategory(name: "Food")

    func open(_ container: ModelContainer) throws -> MoneyStore { try MoneyStore(container: container, now: { [clock] in clock.now }) }

    /// Red Card has a purchase, an EMI, a bill payment, a repeat, a star and an answered bill.
    func makeStore(_ container: ModelContainer) throws -> MoneyStore {
        let store = try open(container)
        try store.save(bank, figure: Money(rupees: 20_000))
        try store.save(red, figure: Money(rupees: 45_000))
        try store.save(blue, figure: Money(rupees: 70_000))
        try store.save(food)
        try store.setBillDays(statement: 6, due: 26, cardID: red.id)
        clock.now += 60
        var draft = EntryDraft(kind: .expense, day: today)
        (draft.amount, draft.accountID, draft.categoryID, draft.note) = (Money(rupees: 900), red.id, food.id, "Dinner")
        let dinner = try store.entry(from: draft)
        try store.save(dinner, repeating: RepeatTerms(.monthly))
        try store.star(EntryTemplate(dinner))
        var phone = EntryDraft(kind: .expense, day: today)
        (phone.amount, phone.accountID, phone.categoryID, phone.emi) = (Money(rupees: 6_000), red.id, food.id, EMITerms(count: 6, firstDay: today))
        try store.save(store.plan(from: phone))
        try store.save(LedgerEntry(kind: .transfer, day: today, createdAt: clock.now, amount: Money(rupees: 3_000), accountID: bank.id, toAccountID: red.id))
        try store.save(LedgerEntry(kind: .expense, day: today, createdAt: clock.now, amount: Money(rupees: 40), accountID: bank.id))
        try store.save(BillAnswer(cardID: red.id, month: today.inMonth, isPaid: true))
        clock.now += 60
        return store
    }

    func same(_ a: Ledger, _ b: Ledger) -> Bool {
        a.accounts == b.accounts && Set(a.entries) == Set(b.entries) && a.plans == b.plans && Set(a.checkpoints) == Set(b.checkpoints) && a.repeats == b.repeats
            && Set(a.billAnswers) == Set(b.billAnswers)
    }

    @Test func deletesTheAccountWithEverythingOnIt() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container), expected = store.ledger.removing(red.id, .withEntries), changes = store.changes
        try store.delete(accountID: red.id, .withEntries)
        #expect(store.changes == changes + 1)
        for ledger in [store.ledger, try open(container).ledger] { #expect(same(ledger, expected)) }
        #expect(store.ledger.entries.count == 1 && store.ledger.billAnswers.isEmpty && store.stars.isEmpty)
        #expect(try Backup(data: store.backup().data()) == store.backup())
    }

    @Test func movesEverythingToAnotherCard() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container), expected = store.ledger.removing(red.id, .movingEntries(to: blue.id))
        let entries = store.ledger.entries.count
        try store.delete(accountID: red.id, .movingEntries(to: blue.id))
        for ledger in [store.ledger, try open(container).ledger] { #expect(same(ledger, expected)) }
        #expect(store.ledger.entries.count == entries && store.ledger.account(red.id) == nil)
        #expect(store.stars.map(\.entry.accountID) == [blue.id])
        #expect(try Backup(data: store.backup().data()) == store.backup())
    }

    @Test(arguments: [true, false]) func undoBringsAllOfItBack(moves: Bool) throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container), before = store.backup()
        let undo = try store.delete(accountID: red.id, moves ? .movingEntries(to: blue.id) : .withEntries)
        try store.send(undo)
        for store in [store, try open(container)] {
            var now = store.backup()
            now.madeAt = before.madeAt
            #expect(Set(now.entries) == Set(before.entries) && Set(now.checkpoints) == Set(before.checkpoints))
            (now.entries, now.checkpoints) = (before.entries, before.checkpoints)
            #expect(now == before)
        }
    }

    /// Undo puts everything back as it was, so it must never take away something newer.
    @Test func undoIsRefusedAfterAnotherChange() throws {
        let store = try makeStore(MoneyStore.container(at: nil))
        let undo = try store.delete(accountID: red.id, .withEntries)
        try store.save(Account(name: "Green Card", group: .creditCard), figure: nil)
        #expect(throws: StoreError.changedSince) { try store.send(undo) }
        #expect(store.ledger.accounts.map(\.name) == ["Main Bank", "Blue Card", "Green Card"])
    }

    @Test func refusesWhatWouldBeWrong() throws {
        let store = try makeStore(MoneyStore.container(at: nil)), changes = store.changes
        #expect(throws: StoreError.hasEntries) { try store.delete(accountID: red.id) }
        #expect(throws: StoreError.accountMissing) { try store.delete(accountID: red.id, .movingEntries(to: bank.id)) }
        #expect(throws: StoreError.accountMissing) { try store.delete(accountID: red.id, .movingEntries(to: red.id)) }
        #expect(throws: StoreError.accountMissing) { try store.delete(accountID: red.id, .movingEntries(to: UUID())) }
        #expect(store.changes == changes)
    }

    @Test func aSharedLimitGoesWithItsLastCard() throws {
        let store = try MoneyStore(container: MoneyStore.container(at: nil), now: { [clock] in clock.now }), group = LimitGroup(name: "Both cards", limit: Money(rupees: 90_000))
        try store.save(red, figure: Money(rupees: 60_000), limit: .shared(group))
        try store.save(blue, figure: nil, limit: .shared(group))
        try store.save(LedgerEntry(kind: .expense, day: today, createdAt: clock.now + 60, amount: Money(rupees: 40), accountID: red.id))
        try store.delete(accountID: red.id, .withEntries)
        #expect(store.ledger.groups.map(\.name) == ["Both cards"])
        try store.delete(accountID: blue.id)
        #expect(store.ledger.groups.isEmpty && store.ledger.checkpoints.isEmpty)
    }

    @Test(arguments: [true, false]) func fiveThousandEntriesAreQuick(moves: Bool) throws {
        let store = try makeStore(MoneyStore.container(at: nil))
        try store.save((0..<5_000).map {
            LedgerEntry(kind: .expense, day: today.adding(days: -$0 / 10), createdAt: clock.now, amount: Money(paise: Int64($0 + 1)), accountID: red.id, note: "Note \($0)")
        })
        let watch = ContinuousClock()
        var undo: Undo?
        let deleting = try watch.measure { undo = try store.delete(accountID: red.id, moves ? .movingEntries(to: blue.id) : .withEntries) }
        let undoing = try watch.measure { try store.send(#require(undo)) }
        #expect(deleting < .seconds(3), "\(deleting)")
        #expect(undoing < .seconds(6), "\(undoing)")
        #expect(store.ledger.entries.count(where: { $0.accountID == red.id }) > 5_000)
    }
}
