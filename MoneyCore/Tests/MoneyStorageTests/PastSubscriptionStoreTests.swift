import Foundation
import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

@MainActor @Suite struct PastSubscriptionStoreTests {
    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)
    let bank = Account(name: "Main Bank", group: .bank), other = Account(name: "Other Bank", group: .bank), fun = MoneyCategory(name: "Fun")

    func makeStore(container: ModelContainer? = nil) throws -> MoneyStore {
        let store = try open(container ?? MoneyStore.container(at: nil))
        try store.save(bank, figure: Money(rupees: 50_000))
        try store.save(other, figure: Money(rupees: 50_000))
        try store.save(fun)
        clock.now += 60
        return store
    }

    func open(_ container: ModelContainer) throws -> MoneyStore { try MoneyStore(container: container, now: { [clock] in clock.now }) }

    /// ₹99 a month since 28 Sep, and ₹199 from 28 Jan on.
    @discardableResult
    func subscribe(_ store: MoneyStore) throws -> RepeatRule {
        var draft = store.ledger.newSubscription(on: today)
        (draft.name, draft.price, draft.since, draft.accountID, draft.categoryID) = ("Music", Money(rupees: 99), Day(2026, 9, 28), bank.id, fun.id)
        (draft.hasDiscount, draft.fullPrice, draft.fullPriceFrom, draft.email, draft.notes) = (true, Money(rupees: 199), Day(2027, 1, 28), "me@example.com", "Student offer")
        let rule = try store.subscription(from: draft)
        try store.save(rule)
        return rule
    }

    /// Cancelled long ago.
    func video(_ change: (inout PastSubscription) -> Void = { _ in }) -> PastSubscription {
        var past = PastSubscription(name: "Video", since: Day(2023, 1, 29), cancelled: Day(2023, 7, 25), paidUntil: Day(2023, 7, 26), price: .zero, renewalPrice: Money(rupees: 119),
                                    frequency: .monthly, email: "me@example.com", notes: "6 months free", accountID: bank.id, categoryID: fun.id)
        change(&past)
        return past
    }

    @Test func emailAndNotesAreThereAfterOpeningAgain() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container: container), music = try subscribe(store)
        let stored = try open(container).ledger.repeats
        #expect(stored == [music] && stored.first?.subscription?.email == "me@example.com" && stored.first?.subscription?.notes == "Student offer")
    }

    @Test func cancellingMovesItToTheHistory() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container: container), music = try subscribe(store), before = store.backup()
        let undo = store.undo(ofRepeat: music.id)
        try store.cancelSubscription(music.id)
        #expect(store.ledger.repeats.isEmpty && store.pastSubscriptions == [music.cancelled(on: today)])
        #expect(try open(container).pastSubscriptions == store.pastSubscriptions)
        // It never pays again.
        clock.now = Day(2027, 3, 1).date()
        store.refreshToday()
        #expect(store.ledger.entries.isEmpty)
        clock.now = today.date()
        store.refreshToday()
        try store.send(undo)
        #expect(store.backup().state == before.state)
    }

    @Test func onlyASubscriptionCanBeCancelled() throws {
        let store = try makeStore()
        var rent = EntryDraft(kind: .expense, day: today)
        (rent.amount, rent.accountID, rent.note) = (Money(rupees: 900), bank.id, "Rent")
        try store.save(store.entry(from: rent), repeating: RepeatTerms(.monthly))
        let before = store.backup()
        #expect(throws: StoreError.subscriptionGone) { try store.cancelSubscription(rent.id) }
        #expect(throws: StoreError.subscriptionGone) { try store.cancelSubscription(UUID()) }
        #expect(store.backup().state == before.state)
    }

    @Test func oneFromLongAgoIsAddedChangedAndDeleted() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container: container), empty = store.backup(), video = video()
        let undoAdding = store.undo(ofPast: video.id)
        try store.save(video)
        #expect(store.pastSubscriptions == [video])
        #expect(try open(container).pastSubscriptions == [video])

        // Everything that can be unknown.
        let changed = self.video { ($0.id, $0.name, $0.cancelled, $0.paidUntil, $0.renewalPrice, $0.frequency, $0.email, $0.notes) = (video.id, "Films", nil, nil, nil, nil, "", "") }
        let undoChanging = store.undo(ofPast: video.id)
        try store.save(changed)
        #expect(try open(container).pastSubscriptions == [changed])
        try store.send(undoChanging)
        #expect(store.pastSubscriptions == [video])

        let undoDeleting = store.undo(ofPast: video.id)
        try store.deletePastSubscription(video.id)
        #expect(try open(container).pastSubscriptions.isEmpty)
        try store.send(undoDeleting)
        #expect(store.pastSubscriptions == [video])
        try store.send(undoAdding)
        #expect(store.backup().state == empty.state)
    }

    @Test func aBadOneIsRefused() throws {
        let store = try makeStore()
        #expect(throws: SubscriptionProblem.nameMissing) { try store.save(video { $0.name = " " }) }
        #expect(throws: SubscriptionProblem.endedBeforeItStarted) { try store.save(video { $0.cancelled = Day(2020, 1, 1) }) }
        #expect(store.pastSubscriptions.isEmpty)
    }

    @Test func itDoesNotKeepAnAccountOrCategory() throws {
        let store = try makeStore()
        try store.save(video())
        #expect(store.canDelete(bank.id) && store.canDelete(categoryID: fun.id))
        try store.delete(categoryID: fun.id)
        try store.delete(accountID: bank.id)
        #expect(store.pastSubscriptions.map(\.accountID) == [nil] && store.pastSubscriptions.map(\.categoryID) == [nil] && store.pastSubscriptions.first?.name == "Video")
        // One that Undo brings back later has neither.
        try store.save(video())
        #expect(store.pastSubscriptions.allSatisfy { $0.accountID == nil && $0.categoryID == nil })
    }

    @Test func itMovesWithTheEntries() throws {
        let store = try makeStore()
        try store.save(video())
        try store.delete(accountID: bank.id, .movingEntries(to: other.id))
        #expect(store.pastSubscriptions.map(\.accountID) == [other.id])
    }

    @Test func aFreeStartAddsNothingUntilItCosts() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container: container)
        var draft = store.ledger.newSubscription(on: today)
        (draft.name, draft.price, draft.accountID, draft.hasDiscount, draft.fullPrice, draft.fullPriceFrom) = ("Chat", .zero, bank.id, true, Money(rupees: 1_999), Day(2027, 2, 20))
        try store.save(store.subscription(from: draft))
        #expect(store.ledger.entries.isEmpty && store.ledger.subscriptions.first?.next == Day(2027, 1, 23))
        clock.now = Day(2027, 2, 24).date()
        let later = try open(container)
        #expect(later.ledger.entries.map(\.amount) == [Money(rupees: 1_999)] && later.ledger.entries.map(\.day) == [Day(2027, 2, 23)])
        #expect(later.ledger.subscriptions.first?.next == Day(2027, 3, 23))
    }

    // MARK: Backup

    @Test func isInTheBackup() throws {
        let store = try makeStore(), copy = try makeStore()
        try subscribe(store)
        try store.save(video())
        try store.save(video { ($0.id, $0.name, $0.cancelled, $0.paidUntil, $0.renewalPrice, $0.frequency, $0.accountID, $0.categoryID) = (UUID(), "Once", nil, nil, nil, nil, nil, nil) })
        try copy.restore(Backup(data: store.backup().data()))
        #expect(copy.pastSubscriptions == store.pastSubscriptions && copy.pastSubscriptions.count == 2)
        #expect(copy.ledger.repeats == store.ledger.repeats && copy.ledger.repeats.first?.subscription?.email == "me@example.com")
    }

    nonisolated static func file(_ details: String) -> Data {
        Data(BackupTests.firstVersion.replacingOccurrences(of: #""rewards":"#, with: """
            "pastSubscriptions":[{"id":"99999999-9999-9999-9999-999999999999","name":"Video","since":20230129,"price":4900\(details)}],"rewards":
            """).utf8)
    }

    @Test func aBackupWithLittleInItOpens() throws {
        let past = try Backup(data: Self.file("")).pastSubscriptions
        #expect(past == [PastSubscription(id: UUID(uuidString: "99999999-9999-9999-9999-999999999999")!, name: "Video", since: Day(2023, 1, 29), price: Money(rupees: 49))])
        #expect(try Backup(data: Data(BackupTests.firstVersion.utf8)).pastSubscriptions.isEmpty)
    }

    @Test(arguments: [#","cancelled":20230231"#, #","paidUntil":0"#, #","renewalPrice":9223372036854775807"#, #","accountID":"99999999-1111-1111-1111-111111111111""#])
    func brokenDetailsAreRefused(details: String) { #expect(throws: BackupError.damaged) { try Backup(data: Self.file(details)) } }
}
