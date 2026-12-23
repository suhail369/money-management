import MoneyCore
import MoneyStorage
import SwiftUI

struct HomeView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let shown = store.ledger.accounts.filter { !$0.isHidden }
        if shown.isEmpty {
            VStack(spacing: 4) {
                EmptyState(symbol: "building.columns", title: "Add your first account",
                           message: "Start with the bank account you use most, then add your cards.",
                           buttonTitle: "Add an account") { router.sheet = .account(nil) }
                if store.isEmpty {
                    Button("Import from Money Manager") { router.path.append(.importing) }
                        .textStyle(.row).foregroundStyle(Color.accentText).frame(minHeight: 44)
                    Button("Restore a backup") { router.path.append(.backup) }
                        .textStyle(.row).foregroundStyle(Color.accentText).frame(minHeight: 44)
                }
            }
            .padding(Metrics.margin)
            .frame(maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    totals
                    DueSoon()
                    HomeBudget()
                    accounts("Accounts", shown.filter { $0.owner == .mine && $0.group.isSpendable })
                    cards("Cards", owner: .mine)
                    accounts("Other", shown.filter { $0.owner == .mine && !$0.group.isSpendable && $0.group != .creditCard })
                    accounts("Family", shown.filter { $0.owner == .family && $0.group != .creditCard })
                    cards("Family cards", owner: .family)
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 14)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var totals: some View {
        let totals = store.ledger.homeTotals(on: store.today)
        let missing = totals.unconfirmedAccounts.count + totals.unconfirmedLines.count
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("In bank").textStyle(.body).foregroundStyle(Color.textSecondary)
                Spacer(minLength: 8)
                StreakChip(report: store.streak) { router.path.append(.streak) }
            }
            AmountText(amount: totals.inBank)
            if !store.ledger.creditLineIDs.isEmpty {
                Text("Card dues \(Text(totals.cardDues.formatted()).foregroundStyle(Color.textPrimary))")
                    .textStyle(.body).foregroundStyle(Color.textSecondary)
            }
            if missing > 0 {
                Button { router.path.append(.balances) } label: {
                    let text = "Doesn't include \(missing) \(missing == 1 ? "account" : "accounts") you haven't set yet"
                    Text("\(text) \(Image(systemName: "chevron.right"))").accessibilityLabel(text)
                        .textStyle(.label).foregroundStyle(Color.warning).multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private func accounts(_ title: String, _ accounts: [Account]) -> some View {
        if !accounts.isEmpty {
            TitledSection(title: title) {
                CardGrid {
                    ForEach(accounts) { account in
                        let balance = store.ledger.balance(of: account.id, on: store.today)
                        Button {
                            if balance == nil { router.sheet = .confirm(.account(account.id)) } else { router.path.append(.account(account.id)) }
                        } label: {
                            AccountCard(name: account.name, symbol: account.group.symbol, color: account.group.color, balance: balance,
                                        footnote: store.confirmedLabel(.account(account.id)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder private func cards(_ title: String, owner: Owner) -> some View {
        let ids = store.ledger.creditLineIDs.filter { id in
            let isMine = store.ledger.cards(in: id).contains { $0.owner == .mine }
            return isMine == (owner == .mine)
        }
        if !ids.isEmpty {
            TitledSection(title: title) {
                CardGrid {
                    ForEach(ids, id: \.self) { id in
                        let line = store.ledger.creditLine(id, on: store.today)
                        Button {
                            if line == nil { router.sheet = store.sheetToSet(id) } else { router.path.append(.creditLine(id)) }
                        } label: {
                            CreditCardCard(name: store.title(of: id), line: line, footnote: footnote(id))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func footnote(_ id: CreditLine.ID) -> String? {
        let names = store.ledger.cards(in: id).map(\.name)
        let shared: String? = if case .limitGroup = id { names.count > 2 ? "\(names.count) cards" : names.joined(separator: ", ") } else { nil }
        return [shared, store.confirmedLabel(id.target)].compactMap(\.self).joined(separator: "\n")
    }
}
