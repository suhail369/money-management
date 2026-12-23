import MoneyCore
import MoneyStorage
import SwiftUI

extension MoneyStore {
    var budgetOverview: BudgetOverview { budgetOverview(on: today) }

    func budgetOverview(on day: Day) -> BudgetOverview {
        BudgetOverview(ledger: ledger, categories: categories, plan: budgets, today: day)
    }

    /// Names the categories on high alert, and for a single one how much is left. Nil when there are none.
    func budgetWarning(_ overview: BudgetOverview) -> String? {
        let ids = overview.onHighAlert
        let names = ids.compactMap { categories[$0]?.name }
        guard let first = names.first else { return nil }
        if names.count == 1, let left = overview.lines.flatMap({ [$0] + $0.inside }).first(where: { $0.id == ids[0] })?.report?.left {
            return left.isNegative ? "\(first) is \((-left).formatted()) over its budget" : "\(first) has only \(left.formatted()) left"
        }
        let who = names.count > 3 ? "\(names.count) categories" : names.formatted(.list(type: .and))
        return "\(who) have used 90% or more of their budgets"
    }
}

extension Month {
    /// Such as `December`.
    var name: String { firstDay.date().formatted(.dateTime.month(.wide)) }
}

/// This month's budget on Home. Tapping it opens the budget page, or the form when nothing is set.
struct HomeBudget: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let overview = store.budgetOverview
        let warning = store.budgetWarning(overview)
        if let report = overview.total {
            Button { router.path.append(.budget) } label: {
                BudgetCard(title: "\(store.today.inMonth.name) budget", report: report, warning: warning)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the budget of each category")
        } else {
            Button {
                if overview.planned == .zero { router.sheet = .budget(categoryID: nil) } else { router.path.append(.budget) }
            } label: { BudgetPrompt(warning: warning) }
            .buttonStyle(.plain)
        }
    }
}

/// Stands where the budget goes until there is one.
private struct BudgetPrompt: View {
    var warning: String?

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: "chart.pie.fill", color: .iconGreen)
            VStack(alignment: .leading, spacing: 2) {
                Text("Set a monthly budget").textStyle(.row).foregroundStyle(Color.accentText)
                Text("See what's left, and when to slow down").textStyle(.label).foregroundStyle(Color.textSecondary)
                if let warning { Text(warning).textStyle(.label).foregroundStyle(Color.danger).padding(.top, 4) }
            }
            Spacer(minLength: 0)
        }
        .card(dashed: true)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The monthly total and what each category may cost.
struct BudgetView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let overview = store.budgetOverview
        let planned = overview.lines.filter(\.hasBudget)
        let others = overview.lines.filter { !$0.hasBudget }
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                total(overview)
                if !planned.isEmpty {
                    TitledSection(title: "Categories") {
                        VStack(spacing: Metrics.cardGap) {
                            ForEach(planned) { line in
                                Button { router.sheet = .budget(categoryID: line.id) } label: { CategoryBudget(line: line) }
                                    .buttonStyle(.plain)
                                    .accessibilityHint("Changes this budget")
                            }
                        }
                    }
                }
                if !others.isEmpty { withoutBudget(others, isFirst: planned.isEmpty) }
                if overview.lines.isEmpty { noCategories }
                if overview.withoutCategory > .zero {
                    Text("\(overview.withoutCategory.formatted()) without a category this month counts only in the total.")
                        .textStyle(.label).foregroundStyle(Color.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Budget")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func total(_ overview: BudgetOverview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { router.sheet = .budget(categoryID: nil) } label: {
                if let report = overview.total {
                    BudgetCard(title: "\(store.today.inMonth.name) budget", report: report)
                } else {
                    BudgetPrompt()
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Changes the monthly total")
            if overview.planned > .zero {
                Text(plannedText(overview)).textStyle(.label).foregroundStyle(isTooMuch(overview) ? Color.warning : .textSecondary)
            }
        }
    }

    private func isTooMuch(_ overview: BudgetOverview) -> Bool { overview.total.map { overview.planned > $0.budget } ?? false }

    private func plannedText(_ overview: BudgetOverview) -> String {
        let start = "Category budgets add up to \(overview.planned.formatted())"
        guard let budget = overview.total?.budget else { return "\(start)." }
        return isTooMuch(overview) ? "\(start), which is \((overview.planned - budget).formatted()) more than your total." : "\(start) of your \(budget.formatted())."
    }

    private func withoutBudget(_ lines: [BudgetOverview.Line], isFirst: Bool) -> some View {
        TitledSection(title: isFirst ? "Categories" : "No budget yet") {
            VStack(spacing: 0) {
                ForEach(lines) { line in
                    if let category = store.categories[line.id] {
                        Button { router.sheet = .budget(categoryID: line.id) } label: {
                            HStack(spacing: 12) {
                                CategoryIcon(category: category)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(category.name).textStyle(.row).foregroundStyle(Color.textPrimary)
                                    Text("\(line.spent.formatted()) spent this month").textStyle(.label).foregroundStyle(Color.textSecondary)
                                }
                                Spacer(minLength: 8)
                                Text("Set").textStyle(.row).foregroundStyle(Color.accentText)
                            }
                            .padding(.vertical, 6)
                            .frame(minHeight: Metrics.rowHeight)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .combine)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var noCategories: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Make categories to give each one its own budget.").textStyle(.body).foregroundStyle(Color.textSecondary)
            Button("Go to categories") { router.path.append(.categories) }.buttonStyle(.pill(.secondary))
        }
    }
}

private extension BudgetOverview.Line {
    /// Its own, or one inside it.
    var hasBudget: Bool { report != nil || inside.contains { $0.report != nil } }
}

/// A category with a budget, and the sub-categories in it that have one.
private struct CategoryBudget: View {
    let line: BudgetOverview.Line

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            BudgetLine(line: line, side: Metrics.rowIcon)
            ForEach(line.inside.filter { $0.report != nil }) { item in
                DashedLine()
                BudgetLine(line: item, side: 32)
            }
        }
        .card()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct BudgetLine: View {
    @Environment(MoneyStore.self) private var store
    let line: BudgetOverview.Line
    let side: CGFloat

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let category = store.categories[line.id] {
                CategoryIcon(category: category, side: side).frame(width: Metrics.rowIcon)
                VStack(alignment: .leading, spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        HStack { name(category); Spacer(minLength: 8); badge }
                        VStack(alignment: .leading, spacing: 4) { name(category); badge }
                    }
                    if let report = line.report {
                        TickBar(fraction: Double(report.percent) / 100, color: report.level.barColor, marker: report.elapsed)
                        ViewThatFits(in: .horizontal) {
                            HStack { left(report); Spacer(minLength: 8); spent(report) }
                            VStack(alignment: .leading, spacing: 2) { left(report); spent(report) }
                        }
                        .textStyle(.label)
                    } else {
                        Text("\(line.spent.formatted()) spent").textStyle(.label).foregroundStyle(Color.textSecondary)
                    }
                }
            }
        }
    }

    private func name(_ category: MoneyCategory) -> some View {
        Text(category.name).textStyle(.row).foregroundStyle(Color.textPrimary).frame(minHeight: 24)
    }

    @ViewBuilder private var badge: some View {
        if let level = line.report?.level, level != .onTrack { Badge(text: level.title, tone: level.badge) }
    }

    private func left(_ report: BudgetReport) -> some View {
        Text(report.left.isNegative ? "\((-report.left).formatted()) over" : "\(report.left.formatted()) left").foregroundStyle(Color.textPrimary)
    }

    private func spent(_ report: BudgetReport) -> some View {
        Text("\(report.spent.formatted()) of \(report.budget.formatted())").foregroundStyle(Color.textSecondary)
    }
}
