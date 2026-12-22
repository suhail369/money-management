import MoneyCore
import MoneyStorage
import SwiftUI

extension AccountGroup {
    var title: String {
        switch self {
        case .cash: "Cash"
        case .bank: "Bank"
        case .creditCard: "Credit card"
        case .debitCard: "Debit card"
        case .savings: "Savings"
        case .prepaid: "Wallet"
        case .investment: "Investment"
        case .overdraft: "Overdraft"
        case .loan: "Loan"
        case .insurance: "Insurance"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .cash: "indianrupeesign"
        case .bank: "building.columns.fill"
        case .creditCard, .debitCard: "creditcard.fill"
        case .savings: "leaf.fill"
        case .prepaid: "wallet.bifold.fill"
        case .investment: "chart.line.uptrend.xyaxis"
        case .overdraft: "arrow.down.circle.fill"
        case .loan: "hand.raised.fill"
        case .insurance: "umbrella.fill"
        case .other: "square.grid.2x2.fill"
        }
    }

    var color: Color {
        switch self {
        case .cash, .overdraft: .iconOrange
        case .bank, .debitCard, .insurance: .iconBlue
        case .creditCard, .other: .iconBlack
        case .savings, .investment: .iconGreen
        case .prepaid, .loan: .iconViolet
        }
    }

    /// Money owed, so its balance is stored below zero.
    var isDebt: Bool { self == .loan || self == .overdraft }

    static let bankKinds: [AccountGroup] = [.bank, .savings, .cash, .debitCard, .prepaid, .investment, .loan, .overdraft, .insurance, .other]
}

extension MoneyStore {
    /// Such as `Confirmed 12 days ago`, or nil when it never was.
    func confirmedLabel(_ target: Checkpoint.Target) -> String? {
        ledger.latestCheckpoint(for: target).map { confirmedLabel(on: $0.day) }
    }

    func confirmedLabel(on day: Day) -> String {
        switch day.days(until: today) {
        case ...0: "Confirmed today"
        case 1: "Confirmed yesterday"
        case let days: "Confirmed \(days) days ago"
        }
    }

    func title(of line: CreditLine.ID) -> String {
        switch line {
        case .account(let id): ledger.account(id)?.name ?? "Card"
        case .limitGroup(let id): ledger.groups.first { $0.id == id }?.name ?? "Shared limit"
        }
    }

    func title(for target: Checkpoint.Target) -> String {
        switch target {
        case .account(let id), .cardOwed(let id): ledger.account(id)?.name ?? "Account"
        case .limitGroup(let id): title(of: .limitGroup(id))
        }
    }
}

extension CreditLine.ID {
    var target: Checkpoint.Target {
        switch self {
        case .account(let id): .account(id)
        case .limitGroup(let id): .limitGroup(id)
        }
    }
}

extension Day {
    /// Such as `Today`, `Yesterday` or `Sun, 20 Dec`.
    func title(today: Day) -> String {
        switch days(until: today) {
        case 0: "Today"
        case 1: "Yesterday"
        default:
            year == today.year ? date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                : date().formatted(.dateTime.day().month(.abbreviated).year())
        }
    }
}
