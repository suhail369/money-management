import Foundation
import MoneyCore
import Testing
@testable import MoneyStorage

@MainActor @Suite struct CurrencyStoreTests {
    let today = Day(2026, 12, 23)
    let bank = Account(name: "Main Bank", group: .bank), other = Account(name: "Second Bank", group: .bank), card = Account(name: "Solo Card", group: .creditCard, creditLimit: Money(rupees: 100_000))
    let original = ForeignAmount(thousandths: 12_500, code: "USD")

    func makeStore(url: URL? = nil) throws -> MoneyStore {
        let clock = Clock(today)
        return try MoneyStore(container: MoneyStore.container(at: url), now: { clock.now })
    }

    func draft(_ kind: EntryKind = .expense, from account: Account) -> EntryDraft {
        var draft = EntryDraft(kind: kind, day: today)
        (draft.amount, draft.accountID, draft.original) = (Money(rupees: 1_105), account.id, original)
        return draft
    }

    @Test func itIsThereAfterOpeningTheAppAgain() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).store")
        let store = try makeStore(url: url)
        try store.save(bank, figure: Money(rupees: 5_000))
        for kind in [EntryKind.expense, .income, .refund] { try store.save(store.entry(from: draft(kind, from: bank))) }
        let again = try makeStore(url: url)
        #expect(again.ledger.entries.map(\.original) == [original, original, original])
        #expect(again.ledger.lastRate(for: "USD") == Decimal(string: "88.4"))
    }

    @Test func removingItKeepsTheRupeesAndUndoBringsItBack() throws {
        let store = try makeStore()
        try store.save(bank, figure: nil)
        try store.save(store.entry(from: draft(from: bank)))
        let entry = try #require(store.ledger.entries.first), undo = store.undo(of: entry.id)
        var edited = store.ledger.draft(editing: entry)
        edited.original = nil
        try store.save(store.entry(from: edited))
        #expect(store.ledger.entries.first?.original == nil && store.ledger.entries.first?.amount == Money(rupees: 1_105))
        try store.send(undo)
        #expect(store.ledger.entries.first?.original == original)
    }

    @Test func transfersAndEMIHaveNone() throws {
        let store = try makeStore()
        for account in [bank, other, card] { try store.save(account, figure: nil) }
        var transfer = draft(.transfer, from: bank)
        transfer.toAccountID = other.id
        #expect(try store.entry(from: transfer).original == nil)
        var phone = draft(from: card)
        phone.emi = EMITerms(count: 3, instalment: Money(rupees: 400), firstDay: today)
        try store.save(store.plan(from: phone))
        #expect(!store.ledger.entries.isEmpty && store.ledger.activity.allSatisfy { $0.original == nil })
    }

    @Test func whatRepeatsIsInRupees() throws {
        let store = try makeStore()
        try store.save(bank, figure: nil)
        var draft = draft(from: bank)
        draft = { var d = $0; d.repeats = RepeatTerms(.weekly); return d }(draft)
        try store.save(store.entry(from: draft), repeating: draft.repeats)
        let rule = try #require(store.ledger.repeats.first)
        #expect(store.ledger.entries.first?.original == original)
        #expect(store.ledger.draft(editing: rule).original == nil)
    }
}
