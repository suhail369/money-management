import Foundation
import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

@MainActor @Suite struct EMIStoreTests {
    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)
    let bank = Account(name: "Main Bank", group: .bank)
    let card = Account(name: "Solo Card", group: .creditCard, creditLimit: Money(rupees: 100_000))
    let shopping = MoneyCategory(name: "Shopping"), home = MoneyCategory(name: "Home")

    /// A confirmed bank and card, and two categories, one minute after confirming.
    func makeStore(container: ModelContainer? = nil) throws -> MoneyStore {
        let store = try open(container ?? MoneyStore.container(at: nil))
        try store.save(bank, figure: Money(rupees: 10_000))
        try store.save(card, figure: Money(rupees: 80_000))
        try store.save(shopping)
        try store.save(home)
        clock.now += 60
        return store
    }

    func open(_ container: ModelContainer) throws -> MoneyStore { try MoneyStore(container: container, now: { [clock] in clock.now }) }

    func draft(_ rupees: Int64 = 60_000, day: Day? = nil, terms: EMITerms? = EMITerms(count: 12, instalment: Money(rupees: 5_415), firstDay: Day(2026, 12, 23))) -> EntryDraft {
        var draft = EntryDraft(kind: .expense, day: day ?? today)
        (draft.amount, draft.accountID, draft.categoryID, draft.note, draft.details) = (Money(rupees: rupees), card.id, shopping.id, " Phone ", "Blue one")
        draft.emi = terms
        return draft
    }

    func left(_ store: MoneyStore) -> Money? { store.ledger.creditLine(.account(card.id), on: store.today)?.left }
    func numbers(_ store: MoneyStore) -> [Int] { store.ledger.entries.compactMap(\.emi?.number).sorted() }

    @Test func buyingBlocksThePriceAndPostsWhatIsDue() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        let plan = try store.plan(from: draft())
        #expect(plan.note == "Phone" && plan.details == "Blue one" && plan.createdAt == clock.now)
        try store.save(plan)
        #expect(store.ledger.plans == [plan])
        #expect(numbers(store) == [1])
        #expect(left(store) == Money(rupees: 20_000))
        #expect(store.ledger.spending(in: today.inMonth).byCategory == [shopping.id: Money(rupees: 5_415)])

        let copy = try open(container)
        #expect(copy.ledger.plans == [plan])
        #expect(copy.ledger.entries == store.ledger.entries)
        #expect(left(copy) == Money(rupees: 20_000))
    }

    @Test func instalmentsPostWhenTheirDayComes() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        try store.save(store.plan(from: draft()))
        let changes = store.changes
        store.refreshToday()
        #expect(store.changes == changes)

        clock.now = Day(2027, 2, 25).date()
        store.refreshToday()
        #expect(numbers(store) == [1, 2, 3])
        #expect(store.ledger.spending(in: Month(2027, 1)).total == Money(rupees: 5_415))
        #expect(left(store) == Money(rupees: 20_000 - 2 * 415))
        #expect(store.changes == changes + 1)

        // Also when the app was closed on that day, and never twice.
        clock.now = Day(2027, 3, 23).date()
        let later = try open(container)
        #expect(numbers(later) == [1, 2, 3, 4])
        #expect(try numbers(open(container)) == [1, 2, 3, 4])

        clock.now = Day(2030, 1, 1).date()
        #expect(try numbers(open(container)) == Array(1...12))
    }

    @Test func aPurchaseBecomesAnEMIAndGoesBack() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        let purchase = try store.entry(from: draft(terms: nil))
        try store.save(purchase)
        #expect(left(store) == Money(rupees: 20_000))

        clock.now += 3600
        var changed = store.ledger.draft(editing: purchase)
        changed.emi = EMITerms(count: 6)
        let undo = store.undo(of: purchase.id)
        try store.save(store.plan(from: changed))
        #expect(store.ledger.entries.isEmpty)
        #expect(store.ledger.plans.first?.createdAt == purchase.createdAt)
        #expect(left(store) == Money(rupees: 20_000))
        #expect(store.ledger.spending(in: today.inMonth).total == .zero)
        #expect(try open(container).ledger.entries.isEmpty)

        var back = try store.ledger.draft(editing: #require(store.ledger.plans.first).purchase)
        back.emi = nil
        try store.save(store.entry(from: back))
        #expect(store.ledger.entries == [purchase] && store.ledger.plans.isEmpty)
        #expect(try open(container).ledger.plans.isEmpty)

        try store.save(store.plan(from: changed))
        try store.send(undo)
        #expect(store.ledger.entries == [purchase] && store.ledger.plans.isEmpty)
    }

    @Test func changingAPlanChangesItsInstalments() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        let plan = try store.plan(from: draft(day: Day(2026, 10, 1), terms: EMITerms(count: 12)))
        try store.save(plan)
        #expect(numbers(store) == [1, 2])

        clock.now += 60
        var changed = store.ledger.draft(editing: plan.purchase)
        #expect(changed.emi == EMITerms(count: 12))
        (changed.emi, changed.categoryID, changed.note) = (EMITerms(count: 6, instalment: Money(rupees: 10_500)), home.id, "Fridge")
        try store.save(store.plan(from: changed))
        for store in [store, try open(container)] {
            #expect(store.ledger.plans.count == 1 && store.ledger.plans.first?.createdAt == plan.createdAt)
            #expect(store.ledger.entries.count == 2)
            #expect(store.ledger.entries.allSatisfy { $0.amount == Money(rupees: 10_500) && $0.categoryID == home.id && $0.note == "Fridge" })
        }
        // Bought later than thought, so fewer instalments are due.
        changed.day = Day(2026, 11, 1)
        try store.save(store.plan(from: changed))
        #expect(numbers(store) == [1])
        #expect(try numbers(open(container)) == [1])
    }

    @Test func deletingTakesItsInstalmentsAlongAndUndoBringsThemBack() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        let lunch = LedgerEntry(kind: .expense, day: today, createdAt: clock.now, amount: Money(rupees: 90), accountID: bank.id)
        try store.save(lunch)
        let plan = try store.plan(from: draft())
        try store.save(plan)
        let before = Set(store.ledger.entries)

        let undo = store.undo(of: plan.id)
        try store.delete(entryID: plan.id)
        #expect(store.ledger.plans.isEmpty && store.ledger.entries == [lunch])
        #expect(left(store) == Money(rupees: 80_000))
        #expect(try open(container).ledger.entries == [lunch])

        try store.send(undo)
        #expect(store.ledger.plans == [plan] && Set(store.ledger.entries) == before)
        #expect(try open(container).ledger.plans == [plan])
    }

    /// Like an entry a repeat added: once deleted, it doesn't come back by itself.
    @Test func aDeletedInstalmentStaysDeleted() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        clock.now = Day(2027, 2, 25).date()
        store.refreshToday()
        let plan = try store.plan(from: draft(day: today))
        try store.save(plan)
        #expect(numbers(store) == [1, 2, 3])
        let second = try #require(store.ledger.entries.first { $0.emi?.number == 2 }), undo = store.undo(of: second.id)
        try store.delete(entryID: second.id)
        store.refreshToday()
        #expect(numbers(store) == [1, 3])
        #expect(try numbers(open(container)) == [1, 3])
        // The price is still blocked, and the others still come.
        #expect(try left(open(container)) == Money(rupees: 20_000 - 415 * 2 + 415))
        let backup = try Backup(data: store.backup().data()), restored = try open(MoneyStore.container(at: nil))
        #expect(backup == store.backup())
        try restored.restore(backup)
        #expect(numbers(restored) == [1, 3])
        clock.now = Day(2027, 3, 25).date()
        restored.refreshToday()
        #expect(numbers(restored) == [1, 3, 4])

        try store.send(undo)
        #expect(numbers(store) == [1, 2, 3])
        store.refreshToday()
        #expect(numbers(store) == [1, 2, 3, 4])
        #expect(store.ledger.plans == [plan])
        #expect(try numbers(open(container)) == [1, 2, 3, 4])
    }

    /// The bank may take another amount one month.
    @Test func undoKeepsWhatWasChangedInOneInstalment() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container: container), plan = try store.plan(from: draft())
        try store.save(plan)
        var change = store.ledger.draft(editing: try #require(store.ledger.entries.first))
        (change.amount, change.accountID, change.categoryID) = (Money(rupees: 5_500), bank.id, home.id)
        try store.save(store.entry(from: change))
        let before = store.ledger.entries, undo = store.undo(of: plan.id)
        try store.delete(entryID: plan.id)
        try store.send(undo)
        #expect(store.ledger.entries == before && store.ledger.plans == [plan])
        #expect(try open(container).ledger.entries == before)
    }

    /// The Undo of one instalment can still be there when the whole EMI goes.
    @Test func anInstalmentComesBackAsAnEntryWithoutItsEMI() throws {
        let store = try makeStore(), plan = try store.plan(from: draft())
        try store.save(plan)
        let first = try #require(store.ledger.entries.first), undo = store.undo(of: first.id)
        try store.delete(entryID: first.id)
        try store.delete(entryID: plan.id)
        try store.send(undo)
        #expect(store.ledger.entries.map(\.emi) == [nil] && store.ledger.entries.map(\.amount) == [first.amount])
    }

    @Test func undoOfSomethingNewRemovesIt() throws {
        let store = try makeStore()
        let plan = try store.plan(from: draft())
        let undo = store.undo(of: plan.id)
        try store.save(plan)
        try store.send(undo)
        #expect(store.ledger.plans.isEmpty && store.ledger.entries.isEmpty)
    }

    @Test func refusesWhatWouldBeWrong() throws {
        let store = try makeStore()
        var onBank = draft()
        onBank.accountID = bank.id
        #expect(throws: StoreError.cardNeeded) { try store.plan(from: onBank) }
        for count in [0, 1, 121] { #expect(throws: StoreError.monthsMissing) { try store.plan(from: draft(terms: EMITerms(count: count))) } }
        #expect(throws: StoreError.monthsMissing) { try store.plan(from: draft(terms: nil)) }
        #expect(throws: StoreError.amountMissing) { try store.plan(from: draft(0)) }
        #expect(throws: StoreError.firstInstalmentTooEarly) { try store.plan(from: draft(terms: EMITerms(count: 6, firstDay: Day(2026, 12, 22)))) }
        #expect(throws: StoreError.instalmentsTooLow) { try store.plan(from: draft(terms: EMITerms(count: 12, instalment: Money(rupees: 541)))) }
        #expect(throws: StoreError.instalmentsTooLow) { try store.plan(from: draft(terms: EMITerms(count: 12, instalment: .zero))) }
        // Banks round to whole rupees.
        #expect(try store.plan(from: draft(25_000, terms: EMITerms(count: 6, instalment: Money(rupees: 4_166)))).instalments.last?.amount == Money(rupees: 4_170))
    }

    /// The first instalment can be a month away, so there may be no entry yet.
    @Test func aCardOrCategoryWithAnEMICannotBeDeleted() throws {
        let store = try makeStore()
        #expect(store.canDelete(card.id) && store.canDelete(categoryID: shopping.id))
        try store.save(store.plan(from: draft(terms: EMITerms(count: 6))))
        #expect(store.ledger.entries.isEmpty)
        #expect(!store.canDelete(card.id) && !store.canDelete(categoryID: shopping.id))
        #expect(store.canDelete(categoryID: home.id))
    }

    @Test func aPurchaseTheBankHasNotProcessedStillCounts() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try makeStore(container: container)
        let plan = try store.plan(from: draft(terms: EMITerms(count: 6)))
        try store.save(plan)
        clock.now += 60
        try store.confirm(.account(card.id), amount: Money(rupees: 79_000), pending: [ReviewItem.ID(entryID: plan.id, side: .from)])
        for store in [store, try open(container)] {
            #expect(left(store) == Money(rupees: 19_000))
            #expect(store.ledger.reviewItems(for: .account(card.id), on: today).map(\.wasPending) == [true])
        }
        #expect(store.confirmations(for: .account(card.id)).first?.correction == Money(rupees: -1_000))
    }

    /// The answer given while adding: was it already in the figure confirmed that day?
    @Test func aPurchaseCanAlreadyBeInTheFigure() throws {
        let store = try makeStore()
        var draft = draft(terms: EMITerms(count: 6))
        draft.isInFromFigure = true
        try store.save(store.plan(from: draft))
        #expect(left(store) == Money(rupees: 80_000))
        #expect(store.ledger.draft(editing: store.ledger.plans[0].purchase).isInFromFigure)
    }
}
