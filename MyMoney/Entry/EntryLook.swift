import MoneyCore
import MoneyStorage
import SwiftUI

extension EntryKind {
    /// In the order they are offered.
    static let offered: [EntryKind] = [.expense, .income, .transfer, .refund]

    var title: String { rawValue.capitalized }

    var detail: String {
        switch self {
        case .expense: "Money you spent"
        case .income: "Salary, interest, cashback"
        case .transfer: "Between your accounts"
        case .refund: "Money back from a shop"
        }
    }

    var symbol: String {
        switch self {
        case .expense: "arrow.up.right"
        case .income: "arrow.down.left"
        case .transfer: "arrow.left.arrow.right"
        case .refund: "arrow.uturn.backward"
        }
    }

    var color: Color {
        switch self {
        case .expense: .iconOrange
        case .income: .iconGreen
        case .transfer: .iconBlue
        case .refund: .iconViolet
        }
    }
}

extension CategoryTree {
    /// Its emoji, its parent's, or the first letter of its name.
    func icon(for category: MoneyCategory) -> String { emoji(for: category) ?? category.name.prefix(1).uppercased() }

    /// Such as `Food, Groceries`.
    func fullName(of category: MoneyCategory) -> String {
        [category.parentID.flatMap { self[$0]?.name }, category.name].compactMap(\.self).joined(separator: ", ")
    }
}

extension MoneyStore {
    /// Such as `₹80,000`, `₹61,500 left` or `You owe ₹40,000`. Nil when it was never confirmed.
    func figureText(for account: Account) -> String? {
        guard let figure = ledger.figure(for: ledger.target(for: account.id), on: today) else { return nil }
        if account.group == .creditCard { return "\(figure.formatted()) left" }
        return account.group.isDebt ? "You owe \((-figure).formatted())" : figure.formatted()
    }

    /// What one side of an entry does to its account, in words.
    func outcomeText(of entry: LedgerEntry, _ side: LedgerEntry.Side) -> String? {
        guard let account = ledger.account(side == .from ? entry.accountID : entry.toAccountID) else { return nil }
        let name = title(for: ledger.target(for: account.id))
        switch ledger.outcome(of: entry, side, on: today) {
        case nil: return "\(name) isn't set yet, so its balance won't show"
        case .becomes(let figure):
            if account.group.isDebt { return "You'll owe \((-figure).formatted()) on \(name)" }
            return "\(name) will have \(figure.formatted())\(account.group == .creditCard ? " left" : "")"
        case .alreadyIn(let figure): return "Already counted in \(name)'s \((account.group.isDebt ? -figure : figure).formatted())"
        case .later: return "\(name) changes on \(entry.day.title(today: today))"
        }
    }
}
