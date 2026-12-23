import Foundation
import MoneyCore
import Testing
@testable import MoneyStorage

@MainActor @Suite struct StatementStoreTests {
    let importing = ImportStoreTests()

    /// 20 Nov is before the balance was confirmed, 23 Dec is the day of confirming.
    private func statement() throws -> Statement {
        let file = try StatementFile(data: Data("""
        Date,Narration,Withdrawal,Deposit,Closing Balance
        20/11/2026,OLD BOOKS,300.00,,8700.00
        23/11/2026,PAY,,9000.00,17700.00
        23/12/2026,CARD SHOP,250.50,,17449.50
        23/12/2026,TEA STALL,10.00,,17439.50
        23/12/2026,BANK CHARGES,18.00,,17421.50
        24/12/2026,LATE BUS,40.00,,17381.50
        """.utf8))
        return try file.statement(file.columns(isDebt: false), isDebt: false)
    }

    @Test func everyMissingRowCanBeAddedOnce() throws {
        let store = try importing.open(MoneyStore.container(at: nil))
        try importing.bringIn(to: store)
        let bank = try #require(store.ledger.accounts.first { $0.group == .bank }), food = try #require(store.categories.all.first { $0.name == "Food" })
        importing.clock.now = Day(2026, 12, 23).date().addingTimeInterval(9 * 3600)
        try store.confirm(.account(bank.id), amount: Money(rupees: 5_000), pending: [])
        importing.clock.now = Day(2026, 12, 24).date().addingTimeInterval(9 * 3600)
        store.refreshToday()

        let rows = try statement(), before = StatementMatch(rows, accountID: bank.id, ledger: store.ledger)
        #expect(before.missing.map(\.text) == ["LATE BUS", "BANK CHARGES", "OLD BOOKS"] && before.extra.isEmpty)
        for row in before.missing {
            var draft = store.ledger.draft(row, as: store.ledger.kind(of: row, accountID: bank.id), accountID: bank.id)
            draft.categoryID = food.id
            try store.save(store.entry(from: draft))
        }
        let after = StatementMatch(rows, accountID: bank.id, ledger: store.ledger)
        #expect(after.missing.isEmpty && after.extra.isEmpty && after.pairs.count == 6)
        // The one before the confirmed day is in that balance already, the one after isn't. For the day itself the form asks, and starts with no.
        #expect(store.ledger.balance(of: bank.id, on: store.today) == Money(rupees: 5_000 - 40 - 18))
        #expect(store.ledger.entries.filter { !$0.details.isEmpty }.allSatisfy { $0.note.isEmpty && !$0.isImported })

        // A later import from Money Manager replaces only what came from there.
        try importing.bringIn(to: store)
        #expect(StatementMatch(rows, accountID: bank.id, ledger: store.ledger).missing.isEmpty)
        #expect(store.ledger.entries.count == 8)
    }
}
