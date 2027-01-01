import Foundation
import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

@MainActor @Suite struct RepeatStoreTests {
    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)
    let bank = Account(name: "Main Bank", group: .bank)
    let cash = Account(name: "Cash", group: .cash)
    let home = MoneyCategory(name: "Home"), salary = MoneyCategory(name: "Salary", kind: .income)

    func makeStore(container: ModelContainer? = nil) throws -> MoneyStore {
        let store = try open(container ?? MoneyStore.container(at: nil))
        try store.save(bank, figure: Money(rupees: 50_000))
        try store.save(cash, figure: Money(rupees: 1_000))
        try store.save(home)
        try store.save(salary)
        clock.now += 60
        return store
    }

    func open(_ container: ModelContainer) throws -> MoneyStore { try MoneyStore(container: container, now: { [clock] in clock.now }) }

    func draft(_ rupees: Int64 = 12_000, _ frequency: Frequency? = .weekly, next: Day? = nil, day: Day? = nil) -> EntryDraft {
        var draft = EntryDraft(kind: .expense, day: day ?? today)
        (draft.amount, draft.accountID, draft.categoryID, draft.note, draft.details) = (Money(rupees: rupees), bank.id, home.id, " Flat rent ", "To the owner")
        draft.repeats = frequency.map { RepeatTerms($0, next: next) }
        return draft
    }

    /// Saves an entry that repeats, the way the add screen does.
    @discardableResult
    func add(_ draft: EntryDraft, to store: MoneyStore) throws -> LedgerEntry {
        let entry = try store.entry(from: draft)
        try store.save(entry, repeating: draft.repeats)
        return entry
    }

    func go(to day: Day, _ store: MoneyStore) {
        clock.now = day.date()
        store.refreshToday()
    }

    func days(_ store: MoneyStore) -> [Day] { store.ledger.entries.filter { $0.repeatID != nil }.map(\.day).sorted() }

    // MARK: Adding by itself

    @Test func aTransferCanEndOnADay() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container: container)
        var transfer = draft(5_000, .monthly)
        (transfer.kind, transfer.toAccountID, transfer.categoryID) = (.transfer, cash.id, nil)
        transfer.repeats?.last = Day(2026, 12, 31)
        #expect(throws: StoreError.lastTooEarly) { try add(transfer, to: store) }
        #expect(store.ledger.entries.isEmpty)
        transfer.repeats?.last = Day(2027, 2, 23)
        let entry = try add(transfer, to: store)
        #expect(try open(container).backup().state == store.backup().state)
        #expect(try Backup(data: store.backup().data()).state == store.backup().state)

        // One more, and back again.
        let rule = try #require(store.ledger.repeats.first), before = store.backup().state, undo = store.undo(ofRepeat: rule.id)
        var change = store.ledger.draft(editing: rule)
        change.repeats?.last = Day(2027, 3, 23)
        try store.save(store.repeatRule(from: change))
        #expect(store.ledger.repeats.first?.left == 3)
        try store.send(undo)
        #expect(store.backup().state == before)

        go(to: Day(2027, 6, 1), store)
        #expect(days(store) == [Day(2027, 1, 23), Day(2027, 2, 23)] && store.ledger.repeats.isEmpty)
        #expect(store.ledger.balance(of: cash.id, on: store.today) == Money(rupees: 16_000))
        #expect(store.ledger.entries.contains { $0.id == entry.id })
    }

    @Test func aSubscriptionHasNoLastDay() throws {
        let store = try makeStore()
        var rent = draft(900, .monthly)
        rent.repeats?.last = Day(2027, 5, 1)
        try add(rent, to: store)
        let rule = try #require(store.ledger.repeats.first)
        try store.save(store.subscription(from: store.ledger.draft(subscription: rule)))
        #expect(store.ledger.subscriptions.count == 1 && store.ledger.repeats.first?.last == nil)
    }

    @Test func savesTheEntryAndItsRepeatTogether() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container), changes = store.changes
        let entry = try add(draft(), to: store)
        #expect(store.changes == changes + 1)
        #expect(store.ledger.entries == [entry] && entry.repeatID == nil)
        let rule = try #require(store.ledger.repeats.first)
        #expect(rule.id == entry.id && rule.frequency == .weekly && rule.next == Day(2026, 12, 30))
        #expect(rule.entry.note == "Flat rent" && rule.entry.details == "To the owner")

        let copy = try open(container)
        #expect(copy.ledger.repeats == [rule])
        #expect(copy.ledger.entries == [entry])
    }

    @Test func addsWhatIsDueOnceHoweverOftenTheAppOpens() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        try add(draft(), to: store)
        let changes = store.changes
        store.refreshToday()
        go(to: Day(2026, 12, 29), store)
        #expect(days(store).isEmpty && store.changes == changes)

        go(to: Day(2026, 12, 30), store)
        store.refreshToday()
        #expect(days(store) == [Day(2026, 12, 30)] && store.changes == changes + 1)
        #expect(store.ledger.balance(of: bank.id, on: store.today) == Money(rupees: 26_000))

        // After two weeks away, with the app closed.
        clock.now = Day(2027, 1, 14).date()
        for _ in 0..<2 {
            let later = try open(container)
            #expect(days(later) == [Day(2026, 12, 30), Day(2027, 1, 6), Day(2027, 1, 13)])
            #expect(later.ledger.repeats.first?.next == Day(2027, 1, 20))
            #expect(later.ledger.entries.allSatisfy { $0.categoryID == home.id && $0.note == "Flat rent" })
        }
        // The clock went back a day, and forward again.
        let later = try open(container)
        go(to: Day(2027, 1, 13), later)
        go(to: Day(2027, 1, 14), later)
        #expect(days(later).count == 3)
    }

    @Test func tellsOnceWhatItAdded() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        try add(draft(), to: store)
        #expect(store.justAdded.isEmpty)
        go(to: Day(2027, 1, 6), store)
        #expect(store.justAdded.map(\.day) == [Day(2026, 12, 30), Day(2027, 1, 6)])
        store.clearJustAdded()
        store.refreshToday()
        #expect(store.justAdded.isEmpty)
        // Also what was added while it opened.
        clock.now = Day(2027, 1, 13).date()
        #expect(try open(container).justAdded.map(\.day) == [Day(2027, 1, 13)])
        #expect(try open(container).justAdded.isEmpty)
    }

    @Test func aDeletedOneStaysGoneAndAChangedOneStaysChanged() throws {
        let store = try makeStore()
        try add(draft(), to: store)
        go(to: Day(2027, 1, 6), store)
        let added = store.ledger.entries.filter { $0.repeatID != nil }.sorted { $0.day < $1.day }
        try store.delete(entryID: added[0].id)
        var change = store.ledger.draft(editing: added[1])
        (change.amount, change.day) = (Money(rupees: 11_000), Day(2027, 1, 5))
        try store.save(store.entry(from: change))
        #expect(store.ledger.entries.first { $0.id == added[1].id }?.repeatID == added[1].repeatID)

        go(to: Day(2027, 1, 13), store)
        #expect(days(store) == [Day(2027, 1, 5), Day(2027, 1, 13)])
        #expect(store.ledger.entries.first { $0.day == Day(2027, 1, 5) }?.amount == Money(rupees: 11_000))
        #expect(store.ledger.entries.first { $0.day == Day(2027, 1, 13) }?.amount == Money(rupees: 12_000))
    }

    @Test func deletingTheFirstOneKeepsTheRepeat() throws {
        let store = try makeStore()
        let entry = try add(draft(), to: store), undo = store.undo(of: entry.id)
        try store.delete(entryID: entry.id)
        #expect(store.ledger.entries.isEmpty && store.ledger.repeats.count == 1)
        try store.send(undo)
        #expect(store.ledger.entries == [entry] && store.ledger.repeats.count == 1)
    }

    // MARK: Undo, change and stop

    @Test func undoingANewOneTakesItsRepeatAlong() throws {
        let store = try makeStore()
        let draft = draft(), undo = store.undo(of: draft.id)
        try add(draft, to: store)
        try store.send(undo)
        #expect(store.ledger.entries.isEmpty && store.ledger.repeats.isEmpty)
    }

    @Test func anOldEntryCanStartToRepeat() throws {
        let store = try makeStore()
        let entry = try add(draft(500, nil, day: Day(2026, 11, 30)), to: store)
        #expect(store.ledger.repeats.isEmpty)
        let rule = RepeatRule(repeating: entry, RepeatTerms(.monthly), today: today), undo = store.undo(ofRepeat: rule.id)
        try store.save(rule)
        #expect(store.ledger.repeats == [rule] && rule.next == Day(2026, 12, 30))
        try store.send(undo)
        #expect(store.ledger.repeats.isEmpty && store.ledger.entries == [entry])
    }

    @Test func changingTheRepeatLeavesEarlierOnes() throws {
        let store = try makeStore()
        try add(draft(), to: store)
        go(to: Day(2026, 12, 30), store)
        let old = try #require(store.ledger.repeats.first)
        var change = store.ledger.draft(editing: old)
        (change.amount, change.accountID, change.repeats) = (Money(rupees: 13_000), cash.id, RepeatTerms(.monthly, next: Day(2027, 1, 10)))
        let undo = store.undo(ofRepeat: old.id), new = try store.repeatRule(from: change)
        #expect(new.id == old.id && new.next == Day(2027, 1, 10) && new.entry.accountID == cash.id)
        try store.save(new)
        go(to: Day(2027, 2, 10), store)
        #expect(days(store) == [Day(2026, 12, 30), Day(2027, 1, 10), Day(2027, 2, 10)])
        #expect(store.ledger.entries.filter { $0.accountID == cash.id }.map(\.amount) == [Money(rupees: 13_000), Money(rupees: 13_000)])
        #expect(store.ledger.entries.filter { $0.accountID == bank.id }.count == 2)
        try store.send(undo)
        // As it was, and it has added what it would have added meanwhile.
        let back = try #require(store.ledger.repeats.first)
        #expect(back.entry == old.entry && back.frequency == old.frequency && back.start == old.start && back.doneThrough == store.today)
    }

    @Test func aRepeatNeedsWhatAnEntryNeeds() throws {
        let store = try makeStore()
        try add(draft(), to: store)
        var change = store.ledger.draft(editing: try #require(store.ledger.repeats.first))
        change.amount = .zero
        #expect(throws: StoreError.amountMissing) { try store.repeatRule(from: change) }
        change.amount = Money(rupees: 1)
        change.categoryID = salary.id
        #expect(throws: StoreError.categoryNotAllowed) { try store.repeatRule(from: change) }
        #expect(throws: StoreError.cannotRepeat) {
            var refund = draft()
            refund.kind = .refund
            try add(refund, to: store)
        }
    }

    @Test func stoppingKeepsWhatWasAdded() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        let entry = try add(draft(), to: store)
        go(to: Day(2026, 12, 30), store)
        let undo = store.undo(ofRepeat: entry.id), rule = store.ledger.repeats
        try store.stopRepeat(entry.id)
        #expect(store.ledger.repeats.isEmpty && store.ledger.entries.count == 2)
        try store.send(undo)
        #expect(store.ledger.repeats == rule)

        try store.stopRepeat(entry.id)
        clock.now = Day(2027, 3, 1).date()
        #expect(try open(container).ledger.entries.count == 2)
    }

    // MARK: Accounts and categories it uses

    /// The repeat that comes back is as it was some days ago.
    @Test func aLateUndoAddsWhatCameDueMeanwhile() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container: container)
        let entry = try add(draft(20, .daily), to: store), undo = store.undo(ofRepeat: entry.id)
        try store.stopRepeat(entry.id)
        go(to: today.adding(days: 2), store)
        try store.send(undo)
        #expect(days(store) == [today.adding(days: 1), today.adding(days: 2)])
        #expect(try days(open(container)) == days(store))
    }

    @Test func aHiddenAccountIsSkippedAndNotCaughtUp() throws {
        let store = try makeStore()
        try add(draft(), to: store)
        try store.setHidden(true, accountID: bank.id)
        go(to: Day(2027, 1, 7), store)
        #expect(days(store).isEmpty && store.justAdded.isEmpty)
        try store.setHidden(false, accountID: bank.id)
        store.refreshToday()
        #expect(days(store).isEmpty)
        go(to: Day(2027, 1, 13), store)
        #expect(days(store) == [Day(2027, 1, 13)])
    }

    @Test func whatARepeatUsesCannotBeDeleted() throws {
        let store = try makeStore()
        let entry = try add(draft(), to: store)
        try store.delete(entryID: entry.id)
        #expect(!store.canDelete(bank.id) && !store.canDelete(categoryID: home.id))
        #expect(throws: StoreError.hasRepeats) { try store.delete(accountID: bank.id) }
        #expect(throws: StoreError.categoryRepeats) { try store.delete(categoryID: home.id) }
        #expect(store.canDelete(cash.id))
        try store.stopRepeat(entry.id)
        try store.delete(accountID: bank.id)
        try store.delete(categoryID: home.id)
    }

    // MARK: Backup

    @Test func anOldBackupCatchesUpWithoutDoubles() throws {
        let store = try makeStore()
        try add(draft(), to: store)
        go(to: Day(2026, 12, 30), store)
        let backup = store.backup()
        go(to: Day(2027, 1, 13), store)
        let now = Set(store.ledger.entries)
        store.clearJustAdded()
        try store.restore(Backup(data: backup.data()))
        #expect(Set(store.ledger.entries) == now)
        // Restoring has its own message, with an Undo that this one must not cover.
        #expect(store.justAdded.isEmpty)
        store.refreshToday()
        #expect(days(store).count == 3)
    }

    // MARK: Stars

    @Test func starsStayInOrderAndKeepTheirOwnCopy() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        let bus = try add(draft(40, nil), to: store), gym = try add(draft(900, nil), to: store)
        try store.star(EntryTemplate(bus))
        clock.now += 1
        try store.star(EntryTemplate(gym))
        // Twice is once.
        try store.star(EntryTemplate(bus))
        #expect(store.stars.map(\.entry) == [EntryTemplate(bus), EntryTemplate(gym)])
        #expect(store.star(for: bus) == store.stars[0])

        var change = store.ledger.draft(editing: bus)
        change.amount = Money(rupees: 45)
        try store.save(store.entry(from: change))
        try store.delete(entryID: gym.id)
        #expect(store.stars.map(\.entry.amount) == [Money(rupees: 40), Money(rupees: 900)])
        #expect(try store.star(for: store.entry(from: change)) == nil)

        let first = store.stars[0]
        try store.unstar(first.id)
        #expect(try open(container).stars.map(\.entry.amount) == [Money(rupees: 900)])
        // Undo puts it back where it was.
        try store.save(first)
        #expect(store.stars.map(\.entry.amount) == [Money(rupees: 40), Money(rupees: 900)])
    }
}
