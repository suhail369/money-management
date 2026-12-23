import MoneyCore
import MoneyStorage
import SwiftUI

/// Every account and card with the figure it still needs. After an import, this is where counting starts.
struct BalancesView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let all = store.figures, open = all.filter { !$0.isSet }
        // The one checked longest ago is the likeliest to be off.
        let done = all.filter(\.isSet).sorted { ($0.confirmed ?? store.today) < ($1.confirmed ?? store.today) }
        List {
            ListIntro(text: open.isEmpty ? "Compare each figure with your bank app. Tap it to confirm it or put it right."
                : "Copy each figure from your bank apps. From then on, what you add keeps it right.")
            if !open.isEmpty {
                Section {
                    ForEach(open, content: row)
                } header: {
                    Text("Still to set: \(open.count)")
                } footer: {
                    Text("Swipe left to hide one you no longer use. Its entries stay in your history.")
                }
            }
            if !done.isEmpty { Section(open.isEmpty ? "" : "Set") { ForEach(done, content: row) } }
            Section {
                Button { router.path.append(.streakSwitches) } label: {
                    label("What ends your streak", "Check it once, before your first streak starts", symbol: "flame.fill", color: .iconOrange, trailing: "chevron.right")
                }
                .listRowBackground(Color.card)
            }
        }
        .contentMargins(.top, 4, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Real balances")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") { router.path = [] } }
    }

    private func row(_ figure: MoneyStore.Figure) -> some View {
        Button { router.sheet = figure.sheet } label: {
            label(figure.name, figure.detail, symbol: figure.group.symbol, color: figure.group.color, trailing: figure.confirmed == store.today ? "checkmark" : "chevron.right")
        }
        .listRowBackground(Color.card)
        .swipeActions {
            if let id = figure.accountID, !figure.isSet { Button("Hide") { router.attempt { try store.setHidden(true, accountID: id) } }.tint(.gray) }
        }
    }

    private func label(_ title: String, _ detail: String, symbol: String, color: Color, trailing: String) -> some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
                Text(detail).textStyle(.label).foregroundStyle(Color.textSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: trailing).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(trailing == "checkmark" ? Color.accentText : .textLargeMuted).accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

extension MoneyStore {
    /// The balance of an account, or the limit of a card or of cards that share one.
    struct Figure: Identifiable {
        let id: Checkpoint.Target
        let name, detail: String
        let group: AccountGroup
        let isSet: Bool
        /// The day it was last confirmed.
        let confirmed: Day?
        /// Where it is entered.
        let sheet: SheetPage
        /// Nil for a shared limit.
        let accountID: UUID?
    }

    /// The same accounts and cards as on Home.
    var figures: [Figure] {
        let accounts = ledger.accounts.filter { !$0.isHidden && $0.group != .creditCard }.map { account in
            let balance = ledger.balance(of: account.id, on: today)
            return Figure(id: .account(account.id), name: account.name, detail: balance.map { detail($0.formatted(), .account(account.id)) } ?? (account.group == .cash ? "How much you have" : "Balance"),
                          group: account.group, isSet: balance != nil, confirmed: ledger.latestCheckpoint(for: .account(account.id))?.day, sheet: .confirm(.account(account.id)), accountID: account.id)
        }
        let cards = ledger.creditLineIDs.map { id in
            let line = ledger.creditLine(id, on: today)
            var accountID: UUID?
            if case .account(let id) = id { accountID = id }
            return Figure(id: id.target, name: title(of: id), detail: line.map { detail("\($0.left.formatted()) left of \($0.limit.formatted())", id.target) } ?? "Limit, and what is left of it",
                          group: .creditCard, isSet: line != nil, confirmed: ledger.latestCheckpoint(for: id.target)?.day, sheet: line == nil ? sheetToSet(id) : .confirm(id.target), accountID: accountID)
        }
        return accounts + cards
    }

    private func detail(_ figure: String, _ target: Checkpoint.Target) -> String {
        [figure, confirmedLabel(target)].compactMap(\.self).joined(separator: "\n")
    }

    /// Accounts and cards without a figure yet.
    var toSet: [Figure] { figures.filter { !$0.isSet } }

    /// A card without a limit needs its form first. One with a limit only needs the available figure.
    func sheetToSet(_ id: CreditLine.ID) -> SheetPage {
        if case .account(let accountID) = id, let card = ledger.account(accountID), card.creditLimit <= .zero { return .account(card) }
        return .confirm(id.target)
    }
}
