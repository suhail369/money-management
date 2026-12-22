import MoneyCore
import SwiftUI

struct SampleHome: View {
    let store: SampleStore
    let onAdd: () -> Void
    let onStreak: () -> Void

    private enum Tab { case home, entries, stats, settings }
    @State private var tab = Tab.home
    @State private var choosesKind = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let ledger = store.ledger
        let totals = ledger.homeTotals(on: store.today)
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("In bank").textStyle(.body).foregroundStyle(Color.textSecondary)
                        Spacer()
                        StreakChip(report: store.streak, action: onStreak)
                    }
                    AmountText(amount: totals.inBank)
                    Text("Card dues \(Text(totals.cardDues.formatted()).foregroundStyle(Color.textPrimary))")
                        .textStyle(.body).foregroundStyle(Color.textSecondary)
                }
                if let report = store.budgetReport { BudgetCard(title: "December budget", report: report) }
                section("Accounts") {
                    grid {
                        ForEach([store.mainBank, store.savings, store.cash]) { account in
                            AccountCard(name: account.name, symbol: symbol(account.group), color: color(account.group),
                                        balance: ledger.balance(of: account.id, on: store.today))
                        }
                    }
                }
                section("Cards") {
                    grid {
                        ForEach([store.travelCard, store.dailyCard]) { card in
                            if let line = ledger.creditLine(.account(card.id), on: store.today) { CreditCardCard(name: card.name, line: line) }
                        }
                    }
                }
                section("Family") {
                    grid {
                        AccountCard(name: store.parents.name, symbol: "figure.2", color: .iconViolet, balance: ledger.balance(of: store.parents.id, on: store.today))
                    }
                }
                section("Recent") {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(store.recentDays, id: \.day) { group in
                            Text(group.day == store.today ? "Today" : group.day.shortTitle)
                                .textStyle(.label).foregroundStyle(Color.textSecondary).padding(.top, 8)
                            ForEach(group.entries) { SampleEntryRow(entry: $0, store: store) }
                        }
                    }
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 14)
            .padding(.bottom, 90)
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) {
            BottomBar(items: [
                .init(page: .home, symbol: "house.fill", title: "Home"),
                .init(page: .entries, symbol: "list.bullet", title: "Entries"),
                .init(page: .stats, symbol: "chart.pie.fill", title: "Stats"),
                .init(page: .settings, symbol: "gearshape.fill", title: "Settings"),
            ], selection: $tab, onAdd: onAdd, onHoldAdd: { choosesKind = true })
            .padding(.bottom, 4)
        }
        .floatingSheet(isPresented: $choosesKind) {
            KindChoices { choosesKind = false; onAdd() }
        }
        .sensoryFeedback(.impact, trigger: choosesKind) { _, isShown in isShown }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func grid(@ViewBuilder content: () -> some View) -> some View {
        let columns = typeSize.isAccessibilitySize ? 1 : 2
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Metrics.cardGap), count: columns),
                         spacing: Metrics.cardGap, content: content)
    }

    private func symbol(_ group: AccountGroup) -> String {
        switch group {
        case .cash: "indianrupeesign"
        case .savings: "leaf.fill"
        default: "building.columns.fill"
        }
    }

    private func color(_ group: AccountGroup) -> Color {
        switch group {
        case .cash: .iconOrange
        case .savings: .iconGreen
        default: .iconBlue
        }
    }
}

struct BudgetCard: View {
    let title: String
    let report: BudgetReport

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
                Spacer()
                Badge(text: report.level.title, tone: report.level.badge)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) { amounts }
                VStack(alignment: .leading, spacing: 2) { amounts }
            }
            TickBar(fraction: Double(report.percent) / 100, color: report.level.barColor,
                    marker: report.elapsed)
            ViewThatFits(in: .horizontal) {
                HStack { spent; Spacer(); pace }
                VStack(alignment: .leading, spacing: 2) { spent; pace }
            }
            .textStyle(.label)
            .foregroundStyle(Color.textSecondary)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var amounts: some View {
        let isOver = report.left.isNegative
        AmountText(amount: isOver ? -report.left : report.left, style: .number, showsPaise: false)
        Text("\(isOver ? "over" : "left of") \(report.budget.formatted())").textStyle(.label).foregroundStyle(Color.textSecondary)
    }

    private var spent: some View { Text("\(report.percent)% spent") }
    private var pace: some View { Text("\(report.safePerDay.formatted()) a day, \(report.daysLeft) days") }
}

struct AccountCard: View {
    let name: String
    let symbol: String
    let color: Color
    /// Nil when the balance was never confirmed.
    let balance: Money?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            IconTile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).textStyle(.label).foregroundStyle(Color.textSecondary).lineLimit(1)
                if let balance {
                    Text(balance.formatted()).textStyle(.title).foregroundStyle(Color.textPrimary)
                        .lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
                } else {
                    Text("Set balance").textStyle(.title).foregroundStyle(Color.accentText)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(dashed: balance == nil)
        .accessibilityElement(children: .combine)
    }
}

struct CreditCardCard: View {
    let name: String
    let line: CreditLine

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            IconTile(symbol: "creditcard.fill", color: .iconBlack)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).textStyle(.label).foregroundStyle(Color.textSecondary).lineLimit(1)
                Text("\(line.left.formatted()) \(Text("left").foregroundStyle(Color.textSecondary))")
                    .textStyle(.title).foregroundStyle(Color.textPrimary).lineLimit(1).minimumScaleFactor(0.6)
            }
            TickBar(fraction: Double(line.used.paise) / Double(max(1, line.limit.paise)), color: .accentText)
            Text("\(line.used.formatted()) used of \(line.limit.formatted())")
                .textStyle(.caption).foregroundStyle(Color.textSecondary).lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }
}

struct SampleEntryRow: View {
    let entry: LedgerEntry
    let store: SampleStore

    var body: some View {
        let category = store.category(entry.categoryID)
        EntryRow(symbol: category?.symbol ?? "arrow.left.arrow.right", color: category?.color ?? .iconBlack,
                 title: entry.note.isEmpty ? category?.name ?? "Transfer" : entry.note, subtitle: subtitle(category?.name),
                 amount: entry.amount, kind: entry.kind)
    }

    private func subtitle(_ category: String?) -> String {
        let account = store.account(entry.accountID)?.name ?? ""
        if let to = store.account(entry.toAccountID)?.name { return "\(account) to \(to)" }
        if let emi = entry.emi { return "\(category ?? "EMI"), EMI \(emi.number) of 6" }
        return [category, account].compactMap(\.self).joined(separator: ", ")
    }
}

private struct KindChoices: View {
    let onPick: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Add").textStyle(.title).foregroundStyle(Color.textPrimary).padding(.bottom, 8)
            row("Expense", "Money you spent", "arrow.up.right", .iconOrange)
            row("Income", "Salary, interest, cashback", "arrow.down.left", .iconGreen)
            row("Transfer", "Between accounts, or a card bill", "arrow.left.arrow.right", .iconBlue)
            row("Refund", "Money back from a shop", "arrow.uturn.backward", .iconViolet)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ title: String, _ detail: String, _ symbol: String, _ color: Color) -> some View {
        Button(action: onPick) {
            HStack(spacing: 12) {
                IconTile(symbol: symbol, color: color, shape: .round)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
                    Text(detail).textStyle(.label).foregroundStyle(Color.textSecondary)
                }
                Spacer()
            }
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
