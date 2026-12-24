import Foundation

/// How this month's budget is going.
public struct BudgetReport: Hashable, Codable, Sendable {
    public enum Level: String, Codable, Sendable { case onTrack, watch, highAlert }

    public let budget: Money
    public let spent: Money
    /// Instalments and repeating entries later this month.
    public let stillDue: Money
    /// Days after today in this month.
    public let daysLeft: Int
    public let level: Level
    /// How much of the month has gone, from 0 to 1.
    public let elapsed: Double

    /// Nil when there is no budget to measure against.
    public init?(budget: Money, spent: Money, stillDue: Money = .zero, today: Day) {
        guard budget > .zero else { return nil }
        self.budget = budget
        self.spent = spent
        self.stillDue = stillDue
        let monthDays = today.inMonth.dayCount
        daysLeft = monthDays - today.day
        elapsed = Double(today.day) / Double(monthDays)

        let committed = (spent + stillDue).paise
        if committed * 10 >= budget.paise * 9 {
            level = .highAlert
        } else if committed * 2 >= budget.paise, committed * Int64(monthDays) > budget.paise * Int64(today.day) {
            level = .watch
        } else {
            level = .onTrack
        }
    }

    /// Negative when over budget.
    public var left: Money { budget - spent - stillDue }

    /// More money back than spent still shows as nothing spent.
    public var percent: Int { max(0, Int(spent.paise * 100 / budget.paise)) }

    public var safePerDay: Money { Money(paise: max(0, left.paise) / Int64(max(1, daysLeft))) }
}

/// What the user plans to spend each month, in total or on one category.
/// It holds until a later one replaces it, so earlier months keep the budget they had.
public struct Budget: Hashable, Sendable {
    /// Nil for the total.
    public var categoryID: UUID?
    public var from: Month
    /// Zero means no budget from this month on.
    public var amount: Money

    public init(_ categoryID: UUID? = nil, from: Month, amount: Money) {
        self.categoryID = categoryID
        self.from = from
        self.amount = amount
    }
}

/// Every budget the user has set, for all months.
public struct BudgetPlan: Equatable, Sendable {
    /// The total first, then by category. Oldest first in each.
    public let all: [Budget]
    private let steps: [UUID?: [Budget]]

    public init(_ budgets: [Budget] = []) {
        all = budgets.sorted { ($0.categoryID?.uuidString ?? "", $0.from) < ($1.categoryID?.uuidString ?? "", $1.from) }
        steps = Dictionary(grouping: budgets, by: \.categoryID).mapValues { $0.sorted { $0.from < $1.from } }
    }

    /// The budget of a category, or the total when nil. Nil when that month has none.
    public func amount(_ categoryID: UUID? = nil, in month: Month) -> Money? {
        steps[categoryID]?.last { $0.from <= month }.flatMap { $0.amount > .zero ? $0.amount : nil }
    }

    /// How the monthly total is going, with this much spent. Nil when the month has none.
    func report(spent: Money, in ledger: Ledger, today: Day) -> BudgetReport? {
        amount(in: today.inMonth).flatMap { BudgetReport(budget: $0, spent: spent, stillDue: ledger.stillDue(after: today), today: today) }
    }
}

/// How the month of `today` is going, in total and for every expense category.
public struct BudgetOverview: Hashable, Sendable {
    public struct Line: Identifiable, Hashable, Sendable {
        /// The category.
        public let id: UUID
        /// A main category's includes everything inside it.
        public let spent: Money
        /// Nil without a budget.
        public let report: BudgetReport?
        /// Its sub-categories.
        public let inside: [Line]
    }

    /// Nil without a monthly total.
    public let total: BudgetReport?
    /// In the user's order.
    public let lines: [Line]
    /// Spent without a category, and transfer fees. It only counts in the total.
    public let withoutCategory: Money

    public init(ledger: Ledger, categories: CategoryTree, plan: BudgetPlan, today: Day) {
        let month = today.inMonth
        let spending = ledger.spending(in: month)
        func line(_ category: MoneyCategory, inside: [Line]) -> Line {
            let ids = Set(inside.map(\.id)).union([category.id])
            let spent = ids.compactMap { spending.byCategory[$0] }.sum()
            let report = plan.amount(category.id, in: month).flatMap {
                BudgetReport(budget: $0, spent: spent, stillDue: ledger.stillDue(after: today, in: ids), today: today)
            }
            return Line(id: category.id, spent: spent, report: report, inside: inside)
        }
        lines = categories.main(.expense).map { main in
            line(main, inside: categories.subcategories(of: main.id).map { line($0, inside: []) })
        }
        total = plan.report(spent: spending.total, in: ledger, today: today)
        withoutCategory = spending.total - lines.map(\.spent).sum()
    }

    /// All category budgets together. One set for a main category already covers what is inside it.
    public var planned: Money {
        lines.map { $0.report?.budget ?? $0.inside.compactMap(\.report?.budget).sum() }.sum()
    }

    /// Categories and sub-categories that have used nearly all of their budget, or more.
    public var onHighAlert: [UUID] {
        lines.flatMap { [$0] + $0.inside }.filter { $0.report?.level == .highAlert }.map(\.id)
    }
}
