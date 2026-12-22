import MoneyCore
import SwiftUI

struct SampleHome: View {
    let store: SampleStore
    let onAdd: () -> Void
    let onStreak: () -> Void

    private enum Tab { case home, entries, stats, settings }
    @State private var tab = Tab.home
    @State private var choosesKind = false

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
                TitledSection(title: "Accounts") {
                    CardGrid {
                        ForEach([store.mainBank, store.savings, store.cash]) { account in
                            AccountCard(name: account.name, symbol: account.group.symbol, color: account.group.color,
                                        balance: ledger.balance(of: account.id, on: store.today))
                        }
                    }
                }
                TitledSection(title: "Cards") {
                    CardGrid {
                        ForEach([store.travelCard, store.dailyCard]) { card in
                            CreditCardCard(name: card.name, line: ledger.creditLine(.account(card.id), on: store.today))
                        }
                    }
                }
                TitledSection(title: "Family") {
                    CardGrid {
                        AccountCard(name: store.parents.name, symbol: "figure.2", color: .iconViolet, balance: ledger.balance(of: store.parents.id, on: store.today))
                    }
                }
                TitledSection(title: "Recent") {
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
        ChoiceRow(title: title, detail: detail, symbol: symbol, color: color, action: onPick)
    }
}
