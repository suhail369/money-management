/// Everything a PDF report says about one period. Follows the same rules as Stats, so both show the same numbers.
public struct Report: Sendable {
    public struct Column: Hashable, Sendable {
        public let period: Period
        public let amount: Money
    }

    /// What is in the accounts and owed on the cards on the day the report is made.
    public struct Balances: Hashable, Sendable {
        public struct Line: Hashable, Sendable {
            public let name: String
            /// The balance, or what is owed on a card. Nil until the user enters a figure.
            public let amount: Money?
            /// Cards only.
            public var line: CreditLine?
        }

        public let inBank: Money
        public let cardDues: Money
        /// Banks, wallets and cash.
        public let accounts: [Line]
        /// Investments, loans and the like. Not part of what is in the bank.
        public let others: [Line]
        /// Cards that share a limit are one line.
        public let cards: [Line]
    }

    public let period: Period
    /// The day it is made.
    public let day: Day
    /// The last day it can speak for. Nil when the period is over.
    public let upTo: Day?
    public let spent: Money
    public let received: Money
    /// Only a month has one.
    public let budget: Money?
    public let spending: [Stats.Line]
    public let income: [Stats.Line]
    /// Spending over time, with the period itself or its months. Empty when there is nothing to compare.
    public let columns: [Column]
    /// Nil without cards.
    public let paid: (accounts: Money, cards: Money)?
    /// The ten that cost the most.
    public let notes: [Stats.NoteLine]
    /// Newest first. Empty when the entries are left out.
    public let days: [DayEntries]
    /// Nil when they are left out.
    public let balances: Balances?
    /// True when a family account would have had something to show.
    public let leavesOutFamily: Bool

    public var leftOver: Money { received - spent }
    public var budgetPercent: Int? { budget.map { max(0, Int(spent.paise * 100 / $0.paise)) } }

    public init(on period: Period, ledger: Ledger, categories: CategoryTree, budgets: BudgetPlan, today: Day, withEntries: Bool, withBalances: Bool) {
        let stats = Stats(ledger: ledger, categories: categories, kind: .expense), incomeStats = Stats(ledger: ledger, categories: categories, kind: .income)
        let inside = ledger.activity.filter { period.contains($0.day) }, own = inside.filter { ledger.owner(of: $0) == .mine }
        self.period = period
        day = today
        // Entries can be dated ahead, and the totals have them too.
        upTo = period.lastDay > today ? max(today, own.map(\.day).max() ?? today) : nil
        spent = stats.total(in: period)
        received = incomeStats.total(in: period)
        budget = if case .month(let month) = period { budgets.amount(in: month) } else { nil }
        spending = stats.lines(in: period)
        income = incomeStats.lines(in: period)
        let columns = period.reportColumns.map { Column(period: $0, amount: stats.total(in: $0)) }
        self.columns = columns.count { $0.amount != .zero } > 1 ? columns : []
        paid = ledger.accounts.contains { $0.group == .creditCard && $0.owner == .mine } ? stats.paidFrom(in: period) : nil
        notes = Array(stats.notes(in: period).filter { !$0.name.isEmpty && $0.amount > .zero }.prefix(10))
        days = withEntries ? DayEntries.list(own.newestFirst) { _ in true } : []
        balances = withBalances ? ledger.reportBalances(on: today) : nil
        leavesOutFamily = own.count < inside.count || withBalances && ledger.accounts.contains { $0.owner == .family && !$0.isHidden }
    }

    /// Such as `2026-11 MyMoney report.pdf`, so files sort by date.
    public static func fileName(_ period: Period) -> String {
        let first = period.firstDay.isoText, last = period.lastDay.isoText
        let name = switch period {
        case .year: String(first.prefix(4))
        case .month: String(first.prefix(7))
        case .week, .dates: first == last ? first : "\(first) to \(last)"
        }
        return "\(name) MyMoney report.pdf"
    }
}

extension Ledger {
    /// False when a report would be empty, also when only family accounts have entries.
    public func hasOwnActivity(in period: Period) -> Bool { activity.contains { period.contains($0.day) && owner(of: $0) == .mine } }

    fileprivate func reportBalances(on day: Day) -> Report.Balances {
        let totals = homeTotals(on: day), shown = accounts.filter { $0.owner == .mine && !$0.isHidden && $0.group != .creditCard }
        let lines = { (accounts: [Account]) in accounts.map { Report.Balances.Line(name: $0.name, amount: self.balance(of: $0.id, on: day)) } }
        let cards = creditLineIDs.compactMap { id -> Report.Balances.Line? in
            let cards = self.cards(in: id)
            guard cards.contains(where: { $0.owner == .mine }) else { return nil }
            let name = switch id {
            case .account: cards.first?.name
            case .limitGroup(let groupID): groups.first { $0.id == groupID }?.name
            }
            let line = creditLine(id, on: day)
            return .init(name: name ?? "Shared limit", amount: line?.dues, line: line)
        }
        return .init(inBank: totals.inBank, cardDues: totals.cardDues, accounts: lines(shown.filter(\.group.isSpendable)),
                     others: lines(shown.filter { !$0.group.isSpendable }), cards: cards)
    }
}

private extension Period {
    /// A year by month. A month or week as the last of twelve, so it can be compared with those before it.
    var reportColumns: [Period] {
        switch self {
        case .year(let year): (1...12).map { .month(Month(year, $0)) }
        case .month, .week: (-11...0).map { adding($0) }
        case .dates: []
        }
    }
}
