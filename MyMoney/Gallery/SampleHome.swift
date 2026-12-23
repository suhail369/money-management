import MoneyCore
import SwiftUI

struct SampleHome: View {
    let store: SampleStore
    let onStreak: () -> Void

    private enum Tab { case home, entries, stats, settings }
    @State private var tab = Tab.home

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
            ], selection: $tab, onAdd: {}, onHoldAdd: {})
            .padding(.bottom, 4)
        }
    }
}

struct SampleEntryRow: View {
    let entry: LedgerEntry
    let store: SampleStore

    var body: some View {
        let category = store.category(entry.categoryID)
        EntryRow(icon: category.map { .emoji($0.emoji) } ?? .symbol("arrow.left.arrow.right", .iconBlack),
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
