import Foundation

public struct Spending: Hashable, Sendable {
    public var total = Money.zero
    /// Entries without a category, and transfer fees, are only in `total`.
    public var byCategory: [UUID: Money] = [:]
}

public struct HomeTotals: Hashable, Sendable {
    public var inBank = Money.zero
    public var cardDues = Money.zero
    public var unconfirmedAccounts: [UUID] = []
    public var unconfirmedLines: [CreditLine.ID] = []
}

extension Ledger {
    private func owner(of entry: LedgerEntry) -> Owner { accountsByID[entry.accountID]?.owner ?? .mine }

    public func spending(in month: Month, owner: Owner = .mine) -> Spending {
        var result = Spending()
        for entry in entries where entry.day.inMonth == month && self.owner(of: entry) == owner {
            let amount: Money
            switch entry.kind {
            case .expense: amount = entry.amount
            case .refund: amount = -entry.amount
            case .transfer: amount = entry.fee
            case .income: continue
            }
            result.total += amount
            if entry.kind != .transfer, let category = entry.categoryID {
                result.byCategory[category, default: .zero] += amount
            }
        }
        return result
    }

    public func income(in month: Month, owner: Owner = .mine) -> Money {
        entries.filter { $0.kind == .income && $0.day.inMonth == month && self.owner(of: $0) == owner }.map(\.amount).sum()
    }

    /// Instalments due later in the same month as `day`.
    public func emiStillDue(after day: Day) -> Money {
        plans.filter { (accountsByID[$0.cardID]?.owner ?? .mine) == .mine }
            .flatMap(\.instalments)
            .filter { $0.day > day && $0.day.inMonth == day.inMonth }
            .map(\.amount).sum()
    }

    /// Family accounts, hidden accounts and savings you can't spend today are left out.
    public func homeTotals(on day: Day) -> HomeTotals {
        var totals = HomeTotals()
        for account in accounts where account.owner == .mine && account.group.isSpendable && !account.isHidden {
            if let balance = balance(of: account.id, on: day) {
                totals.inBank += balance
            } else {
                totals.unconfirmedAccounts.append(account.id)
            }
        }
        for id in creditLineIDs where cards(in: id).contains(where: { $0.owner == .mine }) {
            if let line = creditLine(id, on: day) {
                totals.cardDues += line.dues
            } else {
                totals.unconfirmedLines.append(id)
            }
        }
        return totals
    }
}
