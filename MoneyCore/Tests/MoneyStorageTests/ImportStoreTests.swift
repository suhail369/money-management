import Foundation
import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

@MainActor @Suite struct ImportStoreTests {
    typealias Row = (date: Double, account: String, category: String, note: String, amount: String, kind: String)

    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)

    /// 46379 is 23 Dec 2026 in Excel.
    nonisolated static let rows: [Row] = [
        (46379.5, "Main Bank", "🍜 Food", "Lunch", "250.5", "Exp."), (46379.75, "Main Bank", "🍜 Food", "Tea", "10", "Exp."), (46350.5, "Main Bank", "💰 Salary", "Pay", "9000", "Income"),
        (46338.5, "Blue Card CC", "🏠 Home", "Fridge (1/3)", "1000", "Exp."), (46368.5, "Blue Card CC", "🏠 Home", "Fridge (2/3)", "1000", "Exp."),
        (46399.5, "Blue Card CC", "🏠 Home", "Fridge (3/3)", "1000", "Exp."),
    ]

    static func file(_ rows: [Row] = rows) throws -> MoneyManagerFile { try MoneyManagerFile(data: data(rows)) }

    nonisolated static func data(_ rows: [Row] = rows) throws -> Data {
        let titles = ["Period", "Accounts", "Category", "Note", "INR", "Income/Expense"]
        func text(_ value: String, _ cell: String) -> String { "<c r=\"\(cell)\" t=\"inlineStr\"><is><t>\(value)</t></is></c>" }
        let lines = rows.enumerated().map { index, row in
            let r = index + 2
            return "<row r=\"\(r)\"><c r=\"A\(r)\"><v>\(row.date)</v></c>\(text(row.account, "B\(r)"))\(text(row.category, "C\(r)"))\(text(row.note, "D\(r)"))"
                + "<c r=\"E\(r)\"><v>\(row.amount)</v></c>\(text(row.kind, "F\(r)"))</row>"
        }
        let header = "<row r=\"1\">\(zip(titles, "ABCDEF").map { text($0, "\($1)1") }.joined())</row>"
        return try Packing.zip([("xl/worksheets/sheet1.xml", Data("<worksheet><sheetData>\(header)\(lines.joined())</sheetData></worksheet>".utf8))])
    }

    func open(_ container: ModelContainer) throws -> MoneyStore { try MoneyStore(container: container, now: { [clock] in clock.now }) }

    @discardableResult
    func bringIn(_ rows: [Row] = rows, to store: MoneyStore) throws -> ImportChanges {
        let match = ImportMatch(file: try Self.file(rows), ledger: store.ledger, categories: store.categories)
        let changes = match.changes(to: store.ledger, categories: store.categories, today: store.today)
        try store.apply(changes)
        return changes
    }

    func left(_ store: MoneyStore) -> Money? {
        store.ledger.accounts.first { $0.group == .creditCard }.flatMap { store.ledger.creditLine(.account($0.id), on: store.today)?.left }
    }

    @Test func everythingIsThereAfterReopening() throws {
        let container = try MoneyStore.container(at: nil)
        let store = try open(container)
        try store.save(Account(name: "Cash", group: .cash), figure: Money(rupees: 100))
        try store.save(MoneyCategory(name: "Travel"))
        try bringIn(to: store)
        let reopened = try open(container)
        for store in [store, reopened] {
            // What was there first stays first.
            #expect(store.ledger.accounts.map(\.name) == ["Cash", "Main Bank", "Blue Card CC"])
            #expect(store.categories.all.map(\.name).first == "Travel" && Set(store.categories.all.map(\.name)) == ["Travel", "Food", "Home", "Salary"])
            #expect(store.ledger.entries.count == 5 && store.ledger.plans.count == 1)
            #expect(store.ledger.entries.allSatisfy { $0.isImported })
            #expect(store.ledger.spending(in: today.inMonth).total == Money(paise: 126_050))
        }
        let backup = store.backup(), copy = try Backup(data: backup.data())
        #expect(copy == backup)
    }

    @Test func realBalancesAreEnteredAfterwards() throws {
        let store = try open(MoneyStore.container(at: nil))
        try bringIn(to: store)
        let bank = try #require(store.ledger.accounts.first { $0.group == .bank })
        var card = try #require(store.ledger.accounts.first { $0.group == .creditCard })
        #expect(store.ledger.balance(of: bank.id, on: today) == nil)

        // Today's imported entries are already in what the bank shows.
        try store.confirm(.account(bank.id), amount: Money(rupees: 5_000), pending: [])
        #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 5_000))
        card.creditLimit = Money(rupees: 50_000)
        try store.save(card, figure: Money(rupees: 40_000))
        #expect(left(store) == Money(rupees: 40_000))

        // The last instalment comes by itself, and the limit was blocked for it already.
        clock.now = Day(2027, 1, 12).date()
        store.refreshToday()
        #expect(store.ledger.entries.compactMap(\.emi?.number).sorted() == [1, 2, 3])
        #expect(left(store) == Money(rupees: 40_000))

        // Something new from Money Manager counts from the confirmed balance on.
        let changes = try bringIn(Self.rows + [(46390.5, "Main Bank", "🍜 Food", "Dinner", "100", "Exp.")], to: store)
        #expect(changes.added == 1 && changes.gone == 0)
        #expect(store.ledger.balance(of: bank.id, on: store.today) == Money(rupees: 4_900))
    }

    @Test func whatMoneyManagerNoLongerHasGoes() throws {
        let store = try open(MoneyStore.container(at: nil))
        try bringIn(to: store)
        let kept = Self.rows.filter { $0.note != "Tea" && !$0.note.hasPrefix("Fridge") } + [(46330.5, "Main Bank", "🍜 Food", "Old", "1", "Exp.")]
        try bringIn(kept, to: store)
        #expect(Set(store.ledger.entries.map(\.note)) == ["Lunch", "Pay", "Old"])
        #expect(store.ledger.plans.isEmpty)
    }

    @Test func importedEntriesCanBeTakenOut() throws {
        let store = try open(MoneyStore.container(at: nil))
        #expect(store.importedCount == 0)
        try bringIn(to: store)
        #expect(store.importedCount == 5)
        let bank = try #require(store.ledger.accounts.first { $0.group == .bank })
        try store.confirm(.account(bank.id), amount: Money(rupees: 5_000), pending: [])
        clock.now = Day(2027, 1, 12).date()
        store.refreshToday()
        var draft = EntryDraft(kind: .expense, day: store.today)
        (draft.amount, draft.accountID, draft.note) = (Money(rupees: 70), bank.id, "Mine")
        try store.save(store.entry(from: draft))

        try store.removeImported()
        #expect(store.ledger.entries.map(\.note) == ["Mine"] && store.ledger.plans.isEmpty)
        #expect(store.importedCount == 0)
        #expect(store.ledger.accounts.count == 2 && store.categories.all.count == 3)
        #expect(store.ledger.balance(of: bank.id, on: store.today) == Money(rupees: 4_930))
    }

    @Test func importedHistoryDoesntStartTheStreak() throws {
        let store = try open(MoneyStore.container(at: nil))
        try bringIn(to: store)
        clock.now = Day(2027, 1, 12).date()
        store.refreshToday()
        #expect(store.streak.startDay == store.today && store.streak.unanswered.isEmpty)
    }
}
