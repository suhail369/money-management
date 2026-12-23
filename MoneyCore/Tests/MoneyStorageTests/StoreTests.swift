import Foundation
import MoneyCore
import Testing
@testable import MoneyStorage

/// A clock the tests can move.
final class Clock: @unchecked Sendable {
    var now: Date
    init(_ day: Day, hour: Double = 0) { now = day.date().addingTimeInterval(hour * 3600) }
}

@MainActor @Suite struct StoreTests {
    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)

    func makeStore(url: URL? = nil) throws -> MoneyStore {
        try MoneyStore(container: MoneyStore.container(at: url), now: { [clock] in clock.now })
    }

    let bank = Account(name: "Main Bank", group: .bank)
    let card = Account(name: "Solo Card", group: .creditCard, creditLimit: Money(rupees: 100_000))

    @Test func everythingIsThereAfterReopening() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "money.store")

        let shared = LimitGroup(name: "Shared", limit: Money(rupees: 200_000))
        let member = Account(name: "Card A", group: .creditCard)
        do {
            let store = try makeStore(url: url)
            try store.save(bank, figure: Money(rupees: 10_000, paise: 5))
            try store.save(card, figure: Money(rupees: 70_000))
            try store.save(member, figure: nil)
            try store.save(shared, cardIDs: [member.id], available: Money(rupees: 150_000))
            clock.now += 60
            try store.payCardBill(from: bank.id, to: card.id, amount: Money(rupees: 2_000), day: today, isInFromFigure: false, isInCardFigure: true)
        }
        let store = try makeStore(url: url)
        #expect(store.ledger.accounts.map(\.name) == ["Main Bank", "Solo Card", "Card A"])
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 8_000, paise: 5))
        #expect(store.ledger.creditLine(.account(card.id), on: today)?.left == Money(rupees: 70_000))
        #expect(store.ledger.creditLine(.limitGroup(shared.id), on: today)?.used == Money(rupees: 50_000))
        #expect(store.ledger.entries.first?.toChoice?.isIncluded == true)
    }

    @Test func confirmingRecordsTheCorrection() throws {
        let store = try makeStore()
        try store.save(bank, figure: Money(rupees: 10_000))
        #expect(store.confirmations(for: .account(bank.id)).map(\.correction) == [nil])
        clock.now += 60
        try store.confirm(.account(bank.id), amount: Money(rupees: 9_400), pending: [])
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 9_400))
        #expect(store.confirmations(for: .account(bank.id)).map(\.correction) == [Money(rupees: -600), nil])
        #expect(store.ledger.spending(in: today.inMonth).total == .zero)
    }

    @Test func untickedEntriesStillCountAfterConfirming() throws {
        let store = try makeStore()
        try store.save(bank, figure: Money(rupees: 10_000))
        try store.save(card, figure: Money(rupees: 70_000))
        clock.now += 60
        try store.payCardBill(from: bank.id, to: card.id, amount: Money(rupees: 2_000), day: today, isInFromFigure: false, isInCardFigure: false)
        clock.now += 60
        // Added after the last figure, so it is new. That says nothing about whether the bank has processed it since.
        #expect(store.ledger.reviewItems(for: .account(bank.id), on: today).map(\.wasPending) == [false])
        // The bank app still shows the money, so the payment stays pending.
        let item = try #require(store.ledger.reviewItems(for: .account(bank.id), on: today).first)
        try store.confirm(.account(bank.id), amount: Money(rupees: 10_000), pending: [item.id])
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 8_000))
        #expect(store.confirmations(for: .account(bank.id)).first?.correction == .zero)
        #expect(store.ledger.creditLine(.account(card.id), on: today)?.left == Money(rupees: 72_000))
        #expect(store.ledger.reviewItems(for: .account(bank.id), on: today).map(\.wasPending) == [true])

        clock.now += 60
        try store.confirm(.account(bank.id), amount: Money(rupees: 8_000), pending: [])
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 8_000))
    }

    /// What the app fills in can be saved as it is: nothing jumps on Home.
    @Test func sharingWithTheFilledInFiguresKeepsWhatIsLeft() throws {
        let store = try makeStore()
        let other = Account(name: "Card B", group: .creditCard, creditLimit: card.creditLimit)
        try store.save(card, figure: Money(rupees: 70_000))
        try store.save(other, figure: nil)
        clock.now += 60
        try store.save(LedgerEntry(kind: .expense, day: today, createdAt: clock.now, amount: Money(rupees: 1_500), accountID: other.id))
        clock.now += 60
        let known = store.ledger.sharedLimit(of: [card.id, other.id], on: today)
        let limit = try #require(known.limit)
        #expect(known.left == Money(rupees: 68_500))
        let group = LimitGroup(name: known.name, limit: limit)
        try store.save(group, cardIDs: [card.id, other.id], available: known.left)
        #expect(store.ledger.creditLine(.limitGroup(group.id), on: today)?.left == Money(rupees: 68_500))
        #expect(store.ledger.sharedLimit(of: [card.id, other.id], on: today) == SharedLimit(group: group, name: known.name, limit: limit, used: known.used))
    }

    @Test func sharingAndSplittingALimit() throws {
        let store = try makeStore()
        let other = Account(name: "Card B", group: .creditCard)
        try store.save(card, figure: Money(rupees: 70_000))
        try store.save(other, figure: nil)
        let shared = LimitGroup(name: "Shared", limit: Money(rupees: 150_000))
        try store.save(shared, cardIDs: [card.id, other.id], available: Money(rupees: 100_000))
        #expect(store.ledger.creditLineIDs == [.limitGroup(shared.id)])
        #expect(store.ledger.creditLine(.limitGroup(shared.id), on: today)?.used == Money(rupees: 50_000))
        #expect(store.ledger.amountOwed(onGroupedCard: card.id, on: today) == nil)

        try store.save(shared, cardIDs: [other.id], available: nil)
        #expect(store.ledger.creditLine(.account(card.id), on: today)?.left == Money(rupees: 70_000))
        // The last card leaving takes the group with it.
        try store.save(shared, cardIDs: [], available: nil)
        #expect(store.ledger.groups.isEmpty)
        #expect(store.confirmations(for: .limitGroup(shared.id)).isEmpty)
        #expect(store.ledger.creditLine(.account(other.id), on: today) == nil)
    }

    @Test func cardAndItsSharedLimitAreSavedTogether() throws {
        let store = try makeStore()
        let shared = LimitGroup(name: "Shared", limit: Money(rupees: 150_000))
        try store.save(card, figure: Money(rupees: 100_000), limit: .shared(shared))
        let other = Account(name: "Card B", group: .creditCard)
        try store.save(other, figure: nil, limit: .shared(shared))
        #expect(store.ledger.cards(in: .limitGroup(shared.id)).map(\.name) == ["Solo Card", "Card B"])
        #expect(store.ledger.creditLine(.limitGroup(shared.id), on: today)?.used == Money(rupees: 50_000))

        // A refused limit leaves no half-saved card behind.
        #expect(throws: StoreError.limitMissing) {
            try store.save(Account(name: "Card C", group: .creditCard), figure: nil, limit: .shared(LimitGroup(name: "Empty", limit: .zero)))
        }
        #expect(store.ledger.accounts.count == 2)

        try store.save(card, figure: Money(rupees: 60_000), limit: .own)
        #expect(store.ledger.creditLine(.account(card.id), on: today)?.used == Money(rupees: 40_000))
        #expect(store.ledger.cards(in: .limitGroup(shared.id)).map(\.name) == ["Card B"])
        #expect(throws: StoreError.limitMissing) { try store.save(other, figure: Money(rupees: 5), limit: .own) }
    }

    @Test func tickedCardsShareTheLimitOfTheCardBeingSaved() throws {
        let store = try makeStore()
        let second = Account(name: "Card B", group: .creditCard), third = Account(name: "Card C", group: .creditCard, creditLimit: Money(rupees: 40_000))
        for account in [bank, second] { try store.save(account, figure: nil) }
        try store.save(third, figure: Money(rupees: 40_000))
        let shared = LimitGroup(name: "Shared", limit: Money(rupees: 150_000))
        func names() -> [String] { store.ledger.cards(in: .limitGroup(shared.id)).map(\.name).sorted() }

        // Nothing is saved while the limit is missing, for the ticked card neither.
        #expect(throws: StoreError.limitMissing) {
            try store.save(card, figure: nil, limit: .shared(LimitGroup(name: "Shared", limit: .zero), with: [second.id]))
        }
        #expect(store.ledger.groups.isEmpty && store.ledger.account(second.id)?.limitGroupID == nil)
        // The card has a name, so the message must say which one is missing.
        #expect(throws: StoreError.limitNameMissing) { try store.save(card, figure: nil, limit: .shared(LimitGroup(name: " ", limit: shared.limit))) }

        // A bank account can't use a card's limit.
        try store.save(card, figure: Money(rupees: 100_000), limit: .shared(shared, with: [second.id, bank.id]))
        #expect(names() == ["Card B", "Solo Card"])
        #expect(store.ledger.account(bank.id)?.limitGroupID == nil)
        #expect(store.ledger.creditLine(.limitGroup(shared.id), on: today)?.used == Money(rupees: 50_000))

        // Other ticks: one card leaves, another joins, and what is left of the limit stays as confirmed.
        try store.save(card, figure: nil, limit: .shared(shared, with: [third.id]))
        #expect(names() == ["Card C", "Solo Card"])
        #expect(store.ledger.creditLine(.limitGroup(shared.id), on: today)?.used == Money(rupees: 50_000))

        // Unticked, it has its own limit again.
        try store.save(card, figure: nil, limit: .shared(shared, with: []))
        #expect(names() == ["Solo Card"])
        #expect(store.ledger.creditLine(.account(third.id), on: today)?.limit == Money(rupees: 40_000))
    }

    @Test func aTickedCardLeavesTheLimitItSharedBefore() throws {
        let store = try makeStore()
        let second = Account(name: "Card B", group: .creditCard)
        let first = LimitGroup(name: "First", limit: Money(rupees: 50_000)), new = LimitGroup(name: "New", limit: Money(rupees: 150_000))
        try store.save(second, figure: Money(rupees: 50_000), limit: .shared(first))
        try store.save(card, figure: Money(rupees: 150_000), limit: .shared(new, with: [second.id]))
        #expect(store.ledger.groups.map(\.name) == ["New"])
        #expect(store.ledger.cards(in: .limitGroup(new.id)).count == 2)
    }

    @Test func changedLimitNeedsANewAvailableLimit() throws {
        let store = try makeStore()
        try store.save(card, figure: Money(rupees: 70_000))
        var raised = card
        raised.creditLimit = Money(rupees: 150_000)
        #expect(throws: StoreError.availableLimitNeeded) { try store.save(raised, figure: nil) }
        #expect(store.ledger.accounts.first?.creditLimit == Money(rupees: 100_000))
        try store.save(raised, figure: Money(rupees: 120_000))
        #expect(store.ledger.creditLine(.account(card.id), on: today)?.used == Money(rupees: 30_000))

        let shared = LimitGroup(name: "Shared", limit: Money(rupees: 200_000))
        try store.save(shared, cardIDs: [card.id], available: Money(rupees: 90_000))
        let bigger = LimitGroup(id: shared.id, name: "Shared", limit: Money(rupees: 300_000))
        #expect(throws: StoreError.availableLimitNeeded) { try store.save(bigger, cardIDs: [card.id], available: nil) }
    }

    @Test func refusesNamesAndTypesThatWouldConfuse() throws {
        let store = try makeStore()
        try store.save(bank, figure: nil)
        #expect(throws: StoreError.nameMissing) { try store.save(Account(name: "  ", group: .cash), figure: nil) }
        #expect(throws: StoreError.nameTaken) { try store.save(Account(name: " main bank ", group: .cash), figure: nil) }
        var turned = bank
        turned.group = .creditCard
        #expect(throws: StoreError.typeFixed) { try store.save(turned, figure: nil) }
        turned.group = .savings
        turned.name = "Main bank"
        try store.save(turned, figure: nil)
        #expect(store.ledger.accounts.map(\.name) == ["Main bank"])
        #expect(store.ledger.accounts.first?.group == .savings)
    }

    @Test func accountsWithEntriesCanOnlyBeHidden() throws {
        let store = try makeStore()
        try store.save(bank, figure: Money(rupees: 10_000))
        try store.save(card, figure: Money(rupees: 70_000))
        try store.payCardBill(from: bank.id, to: card.id, amount: Money(rupees: 500), day: today, isInFromFigure: false, isInCardFigure: false)
        #expect(!store.canDelete(card.id))
        #expect(throws: StoreError.hasEntries) { try store.delete(accountID: card.id) }
        try store.setHidden(true, accountID: card.id)
        #expect(store.ledger.homeTotals(on: today).cardDues == .zero)
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 9_500))

        let spare = Account(name: "Spare", group: .cash)
        try store.save(spare, figure: Money(rupees: 5))
        try store.delete(accountID: spare.id)
        #expect(store.ledger.accounts.map(\.name) == ["Main Bank", "Solo Card"])
        #expect(store.confirmations(for: .account(spare.id)).isEmpty)
    }

    @Test func keepsYourOrder() throws {
        let store = try makeStore()
        let cash = Account(name: "Cash", group: .cash)
        for account in [bank, card, cash] { try store.save(account, figure: nil) }
        try store.reorder([cash.id, bank.id, card.id])
        #expect(store.ledger.accounts.map(\.name) == ["Cash", "Main Bank", "Solo Card"])
        try store.save(Account(name: "Newest", group: .cash), figure: nil)
        #expect(store.ledger.accounts.last?.name == "Newest")
    }

    @Test func takesCardsOffHome() throws {
        let store = try makeStore()
        try store.save(bank, figure: Money(rupees: 10_000))
        try store.save(card, figure: Money(rupees: 70_000))
        try store.setOffHome(true, accountIDs: [bank.id, card.id])
        #expect(store.ledger.accounts.map(\.isOffHome) == [true, true])
        #expect(store.ledger.homeTotals(on: today).inBank == Money(rupees: 10_000))
        try store.setOffHome(false, accountIDs: [card.id])
        #expect(store.ledger.accounts.map(\.isOffHome) == [true, false])
        // Changing something else about it leaves this alone.
        var renamed = try #require(store.ledger.account(bank.id))
        renamed.name = "First Bank"
        try store.save(renamed, figure: nil)
        #expect(store.ledger.account(bank.id)?.isOffHome == true)
    }

    @Test func deletingAPaymentAndUndoing() throws {
        let store = try makeStore()
        try store.save(bank, figure: Money(rupees: 10_000))
        try store.save(card, figure: Money(rupees: 70_000))
        clock.now += 60
        try store.payCardBill(from: bank.id, to: card.id, amount: Money(rupees: 500), day: today, isInFromFigure: false, isInCardFigure: false)
        let entry = try #require(store.ledger.entries.first)
        try store.delete(entryID: entry.id)
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 10_000))
        try store.save(entry)
        #expect(store.ledger.entries == [entry])
        #expect(throws: StoreError.amountMissing) {
            try store.payCardBill(from: bank.id, to: card.id, amount: .zero, day: today, isInFromFigure: false, isInCardFigure: false)
        }
    }

    @Test func newestConfirmationWinsEvenIfTheClockMovesBack() throws {
        let store = try makeStore()
        try store.save(bank, figure: Money(rupees: 10_000))
        clock.now -= 3600
        try store.confirm(.account(bank.id), amount: Money(rupees: 9_000), pending: [])
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 9_000))
    }

    @Test func screenMatchesWhatIsStoredAfterEveryKindOfChange() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try MoneyStore(container: container, now: { [clock] in clock.now })
        func check(_ step: String) throws {
            let fresh = try MoneyStore(container: container, now: { [clock] in clock.now })
            #expect(Set(fresh.ledger.entries) == Set(store.ledger.entries), "\(step)")
            #expect(fresh.ledger.accounts == store.ledger.accounts, "\(step)")
            #expect(Set(fresh.ledger.checkpoints) == Set(store.ledger.checkpoints), "\(step)")
        }
        try store.save(bank, figure: Money(rupees: 10_000))
        try store.save(card, figure: Money(rupees: 70_000))
        clock.now += 60
        try store.payCardBill(from: bank.id, to: card.id, amount: Money(rupees: 500), day: today, isInFromFigure: false, isInCardFigure: false)
        try check("pay")
        clock.now += 60
        try store.confirm(.account(bank.id), amount: Money(rupees: 10_000), pending: Set(store.ledger.reviewItems(for: .account(bank.id), on: today).map(\.id)))
        try check("confirm with a pending payment")
        let entry = try #require(store.ledger.entries.first)
        try store.delete(entryID: entry.id)
        try check("delete")
        try store.save(entry)
        try check("undo")
    }

    @Test func midnightMovesToday() throws {
        let store = try makeStore()
        #expect(store.today == today)
        clock.now = Day(2026, 12, 24).date()
        store.refreshToday()
        #expect(store.today == Day(2026, 12, 24))
    }

    @Test func staysFastWithYearsOfEntries() throws {
        let store = try makeStore()
        try store.save(bank, figure: Money(rupees: 10_000))
        try store.save((0..<10_000).map { number in
            LedgerEntry(kind: .expense, day: today.adding(days: -number / 8), createdAt: clock.now, amount: Money(rupees: 1), accountID: bank.id, note: "Note \(number % 300)")
        })
        let confirming = try ContinuousClock().measure { try store.confirm(.account(bank.id), amount: Money(rupees: 9_000), pending: []) }
        let adding = try ContinuousClock().measure {
            try store.save(LedgerEntry(kind: .expense, day: today, createdAt: clock.now + 9, amount: Money(rupees: 5), accountID: bank.id))
        }
        print("10,000 entries: confirming took \(confirming), adding one took \(adding)")
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 8_995))
        #expect(confirming < .seconds(0.5) && adding < .seconds(0.5))
    }
}
