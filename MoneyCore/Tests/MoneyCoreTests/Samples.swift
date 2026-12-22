import Foundation
@testable import MoneyCore

/// Invented accounts and helpers shared by the tests.
enum Sample {
    static let bank = UUID(), savings = UUID(), family = UUID(), fund = UUID()
    static let cardA = UUID(), cardB = UUID(), cardC = UUID(), cardD = UUID(), soloCard = UUID()
    static let shared = UUID()
    static let food = UUID(), shoes = UUID(), rent = UUID()

    static let accounts: [Account] = [
        Account(id: bank, name: "Main Bank", group: .bank),
        Account(id: savings, name: "Second Bank", group: .savings),
        Account(id: family, name: "Parent Bank", group: .bank, owner: .family),
        Account(id: fund, name: "Fund", group: .investment),
        Account(id: soloCard, name: "Solo Card", group: .creditCard, creditLimit: Money(rupees: 100_000)),
        Account(id: cardA, name: "Card A", group: .creditCard, limitGroupID: shared),
        Account(id: cardB, name: "Card B", group: .creditCard, limitGroupID: shared),
        Account(id: cardC, name: "Card C", group: .creditCard, limitGroupID: shared),
        Account(id: cardD, name: "Card D", group: .creditCard, limitGroupID: shared),
    ]
    static let groups = [LimitGroup(id: shared, name: "Shared", limit: Money(rupees: 200_000))]

    /// 23 Dec 2026 at the given hour.
    static func at(_ hour: Int, day: Int = 23) -> Date {
        var c = DateComponents()
        c.calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")
        (c.year, c.month, c.day, c.hour) = (2026, 12, day, hour)
        return c.date!
    }

    static let today = Day(2026, 12, 23)

    static func confirmed(_ target: Checkpoint.Target, rupees: Int64, day: Int = 23, hour: Int = 20) -> Checkpoint {
        Checkpoint(target: target, day: Day(2026, 12, day), at: at(hour, day: day), amount: Money(rupees: rupees))
    }

    static func spend(_ rupees: Int64, from account: UUID = bank, day: Day = today, created: Date? = nil,
                      category: UUID? = nil) -> LedgerEntry {
        LedgerEntry(kind: .expense, day: day, createdAt: created ?? at(21), amount: Money(rupees: rupees),
                    accountID: account, categoryID: category)
    }

    static func transfer(_ rupees: Int64, from: UUID, to: UUID, fee: Int64 = 0, day: Day = today,
                         created: Date? = nil) -> LedgerEntry {
        LedgerEntry(kind: .transfer, day: day, createdAt: created ?? at(21), amount: Money(rupees: rupees),
                    fee: Money(rupees: fee), accountID: from, toAccountID: to)
    }

    static func ledger(_ entries: [LedgerEntry] = [], _ checkpoints: [Checkpoint] = [], plans: [EMIPlan] = []) -> Ledger {
        Ledger(accounts: accounts, groups: groups, entries: entries, checkpoints: checkpoints, plans: plans)
    }
}
