import MoneyCore
import MoneyStorage
import SwiftUI

extension EntryKind {
    /// In the order they are offered.
    static let offered: [EntryKind] = [.expense, .income, .transfer, .refund]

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
        ledger.account(side == .from ? entry.accountID : entry.toAccountID).map { text(ledger.outcome(of: entry, side, on: today), for: $0, day: entry.day) }
    }

    /// What buying on EMI does to the card, and what follows each month.
    func outcomeText(of plan: EMIPlan) -> String {
        let card = ledger.account(plan.cardID).map { text(ledger.outcome(of: plan, on: today), for: $0, day: plan.purchaseDay) }
        let monthly = "\(plan.instalmentAmount.formatted()) a month for \(plan.count) months. First: \(plan.firstDay.title(today: today))"
        return [card, monthly].compactMap(\.self).joined(separator: "\n")
    }

    private func text(_ outcome: EntryOutcome?, for account: Account, day: Day) -> String {
        let name = title(for: ledger.target(for: account.id))
        switch outcome {
        case nil: return "\(name) isn't set yet, so its balance won't show"
        case .becomes(let figure):
            if account.group.isDebt { return "You'll owe \((-figure).formatted()) on \(name)" }
            return "\(name) will have \(figure.formatted())\(account.group == .creditCard ? " left" : "")"
        case .alreadyIn(let figure):
            if account.group.isDebt { return "You still owe \((-figure).formatted()) on \(name)" }
            return "\(name) stays at \(figure.formatted())\(account.group == .creditCard ? " left" : "")"
        case .later: return "\(name) changes on \(day.title(today: today))"
        }
    }
}
