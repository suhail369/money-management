import Foundation
import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

/// Changes as plain values: what each one does needs no clock, database or screen.
@MainActor @Suite struct StoreEventTests {
    let clock = Clock(Day(2026, 12, 23)), today = Day(2026, 12, 23), trouble = Trouble()
    let bank = Account(name: "Main Bank", group: .bank)

    var moment: Moment { Moment(now: clock.now, today: today, id: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!) }

    func makeStore(_ container: ModelContainer) throws -> MoneyStore {
        try MoneyStore(database: Database(container, commit: trouble.commit), photos: PhotoStore(container: container), now: { [clock] in clock.now }, newID: { UUID() })
    }

    func lunch(_ rupees: Int64 = 250) -> LedgerEntry {
        LedgerEntry(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!, kind: .expense, day: today, createdAt: clock.now, amount: Money(rupees: rupees), accountID: bank.id, note: "Lunch")
    }

    @Test func theSameEventAlwaysGivesTheSameState() throws {
        let empty = MoneyState(), event = StoreEvent.accountSaved(bank, figure: Money(rupees: 900), limit: .unchanged)
        let first = try empty.after(event, at: moment), second = try empty.after(event, at: moment)
        #expect(first == second && empty == MoneyState())
        #expect(first.accounts == [bank])
        #expect(first.checkpoints == [Checkpoint(id: moment.id, target: .account(bank.id), day: today, at: clock.now, amount: Money(rupees: 900))])
    }

    @Test func whatIsDueComesWithAnyEvent() throws {
        let rule = RepeatRule(repeating: lunch(), RepeatTerms(.daily), today: today)
        let state = try MoneyState().after(.accountSaved(bank, figure: nil, limit: .unchanged), at: moment).after(.repeatSaved(rule), at: moment)
        let later = try state.after(.dayCame, at: Moment(now: clock.now, today: today.adding(days: 2), id: UUID()))
        #expect(later.entries.map(\.day) == [today.adding(days: 1), today.adding(days: 2)])
        #expect(try later.after(.dayCame, at: Moment(now: clock.now, today: today.adding(days: 2), id: UUID())) == later)
    }

    @Test func undoIsAnEvent() throws {
        let store = try makeStore(MoneyStore.container(at: nil)), entry = lunch()
        try store.save(bank, figure: nil)
        #expect(store.undo(of: entry.id) == Undo(.entryDeleted(entry.id, stopsRepeat: true)))
        try store.save(entry)
        #expect(store.undo(of: entry.id) == Undo(.entriesSaved([entry])))
    }

    @Test func aChangeThatChangesNothingIsntOne() throws {
        let store = try makeStore(MoneyStore.container(at: nil))
        try store.save(bank, figure: nil)
        try store.save(lunch())
        let changes = store.changes
        try store.save(lunch())
        try store.setHidden(false, accountID: bank.id)
        try store.delete(entryID: UUID())
        #expect(store.changes == changes)
    }

    @Test func aFullDiskChangesNothing() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container)
        try store.save(bank, figure: Money(rupees: 900))
        try store.save(lunch())
        let before = store.state, changes = store.changes
        for event in [StoreEvent.entriesSaved([lunch(300)]), .entryDeleted(lunch().id, stopsRepeat: false), .restored(MoneyState()), .accountHidden(bank.id, true)] {
            trouble.next = .full
            #expect(throws: Trouble.DiskFull.self) { try store.send(event) }
            #expect(store.state == before && store.changes == changes)
        }
        // Nothing of what failed is saved along with the next change.
        try store.save(MoneyCategory(name: "Food"))
        #expect(store.state.entries == before.entries && store.state.accounts == before.accounts && store.categories.all.map(\.name) == ["Food"])
        #expect(try Database(container).load() == store.state)
    }

    @Test(arguments: [Trouble.Kind.killedBefore, .killedAfter]) func killedWhileSavingLeavesAllOrNothing(_ kind: Trouble.Kind) throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container)
        try store.save(bank, figure: nil)
        try store.save(lunch())
        let before = store.state, event = StoreEvent.accountDeleted(bank.id, .withEntries), after = try before.after(event, at: moment)
        trouble.next = kind
        #expect(throws: Trouble.Killed.self) { try store.send(event) }
        let again = try MoneyStore(container: container, now: { [clock] in clock.now })
        #expect(again.state == (kind == .killedAfter ? after : before))
    }

    /// The payment and what was said about the bill go back together, or neither does.
    @Test func undoOfAPaidBillIsOneChange() throws {
        let store = try makeStore(MoneyStore.container(at: nil)), card = Account(name: "Solo Card", group: .creditCard, creditLimit: Money(rupees: 50_000))
        for account in [bank, card] { try store.save(account, figure: nil) }
        try store.setBillDays(statement: 5, due: 25, cardID: card.id)
        try store.save(LedgerEntry(kind: .expense, day: Day(2026, 12, 1), createdAt: clock.now, amount: Money(rupees: 800), accountID: card.id))
        let bill = try #require(store.ledger.bills(of: card.id, on: today)?.latest), before = store.state
        let payment = try store.billPayment(from: bank.id, to: card.id, amount: Money(rupees: 800), day: today, isInFromFigure: false, isInCardFigure: false)
        let undo = store.undo(ofPaying: payment, closing: bill)
        try store.save(payment, closing: bill)
        #expect(store.ledger.entries.count == 2 && store.ledger.billAnswers.map(\.isPaid) == [true])

        trouble.next = .full
        #expect(throws: Trouble.DiskFull.self) { try store.send(undo) }
        #expect(store.ledger.entries.count == 2 && store.ledger.billAnswers.count == 1)
        let changes = store.changes
        try store.send(undo)
        #expect(store.state == before && store.changes == changes + 1)
    }
}
