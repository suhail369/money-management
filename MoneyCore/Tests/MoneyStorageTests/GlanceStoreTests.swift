import Foundation
import MoneyCore
import Testing
@testable import MoneyStorage

@MainActor @Suite struct GlanceStoreTests {
    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)
    let bank = Account(name: "Main Bank", group: .bank)
    let card = Account(name: "Solo Card", group: .creditCard, creditLimit: Money(rupees: 100_000))
    let home = MoneyCategory(name: "Home")

    func makeStore() throws -> MoneyStore { try MoneyStore(container: MoneyStore.container(at: nil), now: { [clock] in clock.now }) }

    /// A bank and a card, rent every week, a phone on EMI with interest, and a budget that changes nothing by itself.
    func makeBusyStore() throws -> MoneyStore {
        let store = try makeStore()
        try store.save(bank, figure: Money(rupees: 50_000))
        try store.save(card, figure: Money(rupees: 80_000))
        try store.save(home)
        try store.setBudgets([nil: Money(rupees: 30_000)])
        clock.now += 60
        var rent = EntryDraft(kind: .expense, day: today)
        (rent.amount, rent.accountID, rent.categoryID, rent.repeats) = (Money(rupees: 1_200), bank.id, home.id, RepeatTerms(.weekly))
        try store.save(store.entry(from: rent), repeating: rent.repeats)
        var phone = EntryDraft(kind: .expense, day: today)
        (phone.amount, phone.accountID, phone.categoryID) = (Money(rupees: 12_000), card.id, home.id)
        phone.emi = EMITerms(count: 6, instalment: Money(rupees: 2_100), firstDay: Day(2026, 12, 28))
        try store.save(store.plan(from: phone))
        return store
    }

    /// The app isn't open at midnight, so what a widget shows then was worked out before.
    @Test func eachDayAheadIsWhatTheAppShowsWhenItComes() async throws {
        let store = try makeBusyStore()
        let glances = await store.glances(days: 40)
        #expect(glances.map(\.day) == (0..<40).map { today.adding(days: $0) })
        #expect(Set(glances.map(\.inBank)).count == 6, "rent comes off five more times")
        #expect(Set(glances.map(\.cardDues)).count == 3, "two instalments come in")
        for glance in glances {
            clock.now = glance.day.date()
            store.refreshToday()
            #expect(Glance(ledger: store.ledger, budgets: store.budgets, today: store.today) == glance)
        }
    }

    @Test func lookingAheadChangesNothing() async throws {
        let store = try makeBusyStore()
        let before = store.backup(), changes = store.changes
        _ = await store.glances(days: 40)
        #expect(store.backup() == before && store.changes == changes)
    }

    @Test func thereIsNothingToShowWithoutAnAccount() async throws {
        let store = try makeStore()
        #expect(await store.glances(days: 3).isEmpty)
        try store.save(bank, figure: nil)
        #expect(await store.glances(days: 3).count == 3)
        try store.setHidden(true, accountID: bank.id)
        #expect(await store.glances(days: 3).isEmpty)
    }
}
