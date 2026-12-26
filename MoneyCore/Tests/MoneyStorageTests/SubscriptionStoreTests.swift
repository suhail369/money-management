import Foundation
import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

@MainActor @Suite struct SubscriptionStoreTests {
    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)
    let bank = Account(name: "Main Bank", group: .bank), card = Account(name: "Card", group: .creditCard, creditLimit: Money(rupees: 50_000)), fun = MoneyCategory(name: "Fun")

    func makeStore(container: ModelContainer? = nil) throws -> MoneyStore {
        let store = try open(container ?? MoneyStore.container(at: nil))
        try store.save(bank, figure: Money(rupees: 50_000))
        try store.save(card, figure: Money(rupees: 50_000))
        try store.save(fun)
        clock.now += 60
        return store
    }

    func open(_ container: ModelContainer) throws -> MoneyStore { try MoneyStore(container: container, now: { [clock] in clock.now }) }

    /// ₹99 a month since 28 Sep, and ₹199 from 28 Jan on.
    func draft(_ store: MoneyStore, _ change: (inout SubscriptionDraft) -> Void = { _ in }) -> SubscriptionDraft {
        var draft = store.ledger.newSubscription(on: today)
        (draft.name, draft.price, draft.since, draft.accountID, draft.categoryID) = ("Music", Money(rupees: 99), Day(2026, 9, 28), card.id, fun.id)
        (draft.hasDiscount, draft.fullPrice, draft.fullPriceFrom) = (true, Money(rupees: 199), Day(2027, 1, 28))
        change(&draft)
        return draft
    }

    @discardableResult
    func add(_ draft: SubscriptionDraft, to store: MoneyStore) throws -> Undo {
        let rule = try store.subscription(from: draft), undo = store.undo(ofSaving: rule)
        try store.save(rule)
        return undo
    }

    func go(to day: Day, _ store: MoneyStore) {
        clock.now = day.date()
        store.refreshToday()
    }

    func payments(_ store: MoneyStore) -> [Money] { store.ledger.entries.filter { $0.repeatID != nil }.sorted { $0.day < $1.day }.map(\.amount) }

    @Test func isThereAfterOpeningAgain() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container: container)
        try add(draft(store), to: store)
        let music = try #require(store.ledger.subscriptions.first)
        #expect(music.subscription == Subscription(since: Day(2026, 9, 28), discount: .init(fullPrice: Money(rupees: 199), from: Day(2027, 1, 28))))
        #expect(store.ledger.entries.isEmpty && music.next == Day(2026, 12, 28))
        #expect(try open(container).ledger.repeats == [music])

        // Without the discount, and then only a repeating entry.
        try add(draft(store) { $0.hasDiscount = false }, to: store)
        #expect(try open(container).ledger.subscriptions.compactMap(\.subscription?.discount).count == 1)
        var plain = music
        plain.subscription = nil
        try store.save(plain)
        #expect(try open(container).ledger.repeats.contains(plain))
    }

    @Test func paysThePriceOfEachDay() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container: container)
        try add(draft(store), to: store)
        go(to: Day(2027, 1, 27), store)
        #expect(payments(store) == [Money(rupees: 99)])
        // With the app closed while the price went up.
        clock.now = Day(2027, 2, 28).date()
        let later = try open(container)
        #expect(payments(later) == [Money(rupees: 99), Money(rupees: 199), Money(rupees: 199)])
        #expect(later.ledger.subscriptions.first?.currentAmount == Money(rupees: 199))
    }

    @Test func aPaymentDueTodayIsAddedAtOnceAndUndoTakesItAlong() throws {
        let store = try makeStore(), before = store.backup()
        let undo = try add(draft(store) { ($0.since, $0.hasDiscount) = (today, false) }, to: store)
        #expect(payments(store) == [Money(rupees: 99)] && store.ledger.entries.first?.day == today)
        // The user did this just now, so it isn't news.
        #expect(store.justAdded.isEmpty)
        try store.send(undo)
        #expect(store.ledger.entries.isEmpty && store.ledger.repeats.isEmpty && store.backup().state == before.state)
    }

    @Test func aChangeCanBeUndone() throws {
        let store = try makeStore()
        try add(draft(store), to: store)
        let old = try #require(store.ledger.subscriptions.first)
        var change = store.ledger.draft(subscription: old)
        (change.name, change.hasDiscount) = ("Songs", false)
        let undo = try add(change, to: store)
        #expect(store.ledger.repeats.map(\.entry.note) == ["Songs"] && store.ledger.repeats.first?.subscription?.discount == nil)
        try store.send(undo)
        #expect(store.ledger.repeats == [old])
    }

    @Test func aRepeatingEntryBecomesASubscriptionWithoutPayingTwice() throws {
        let store = try makeStore()
        var gym = EntryDraft(kind: .expense, day: today)
        (gym.amount, gym.accountID, gym.note) = (Money(rupees: 900), bank.id, "Gym")
        try store.save(store.entry(from: gym), repeating: RepeatTerms(.monthly))
        let rule = try #require(store.ledger.repeats.first)
        try add(store.ledger.draft(subscription: rule), to: store)
        #expect(store.ledger.entries.count == 1 && store.ledger.subscriptions.map(\.next) == [rule.next] && store.ledger.repeats.count == 1)
        #expect(store.ledger.subscriptions.first?.subscription?.since == today)
    }

    @Test func onlySpendingCanBeOne() throws {
        let store = try makeStore()
        var rule = try store.subscription(from: draft(store))
        rule.entry.kind = .income
        rule.entry.categoryID = nil
        try store.save(rule)
        #expect(store.ledger.repeats.count == 1 && store.ledger.subscriptions.isEmpty)
    }

    @Test func movesWithItsAccount() throws {
        let store = try makeStore()
        try add(draft(store), to: store)
        let other = Account(name: "New Card", group: .creditCard, creditLimit: Money(rupees: 50_000))
        try store.save(other, figure: nil)
        try store.delete(accountID: card.id, .movingEntries(to: other.id))
        #expect(store.ledger.subscriptions.first?.entry.accountID == other.id && store.ledger.subscriptions.first?.subscription?.discount != nil)
    }

    // MARK: Backup

    @Test func isInTheBackup() throws {
        let store = try makeStore()
        try add(draft(store), to: store)
        try add(draft(store) { $0.hasDiscount = false }, to: store)
        let copy = try makeStore()
        try copy.restore(Backup(data: store.backup().data()))
        #expect(copy.ledger.repeats == store.ledger.repeats && copy.ledger.subscriptions.count == 2)
    }

    nonisolated static let withRepeat = BackupTests.firstVersion.replacingOccurrences(of: #""rewards":"#, with: """
        "repeats":[{"id":"88888888-8888-8888-8888-888888888888","createdAt":819630000,"frequency":"monthly","start":20261228,"doneThrough":20261223,"entry":{"kind":"expense","amount":9900,"fee":0,
        "accountID":"11111111-1111-1111-1111-111111111111","note":"Music","details":""}}],"rewards":
        """)

    static func withDetails(_ details: String) -> String { withRepeat.replacingOccurrences(of: #""frequency":"monthly""#, with: #""frequency":"monthly",\#(details)"#) }

    @Test func aBackupFromBeforeStillOpens() throws {
        let store = try makeStore()
        try store.restore(Backup(data: Data(Self.withRepeat.utf8)))
        #expect(store.ledger.repeats.map(\.entry.note) == ["Music"] && store.ledger.subscriptions.isEmpty)
        try store.restore(Backup(data: Data(Self.withDetails(#""since":20260928,"fullPrice":19900,"fullPriceFrom":20270128"#).utf8)))
        #expect(store.ledger.subscriptions.first?.renewalAmount == Money(rupees: 199))
    }

    @Test(arguments: [#""since":20260931"#, #""since":20260928,"fullPrice":19900"#, #""since":20260928,"fullPriceFrom":20270128"#, #""fullPrice":19900,"fullPriceFrom":20270128"#,
                      #""since":20260928,"fullPrice":9223372036854775807,"fullPriceFrom":20270128"#])
    func brokenDetailsAreRefused(details: String) throws {
        #expect(throws: BackupError.damaged) { try Backup(data: Data(Self.withDetails(details).utf8)) }
    }
}
