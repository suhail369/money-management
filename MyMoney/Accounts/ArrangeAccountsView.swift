import MoneyCore
import MoneyStorage
import SwiftUI

/// Every account in one list: drag to reorder, tap to edit, swipe to hide.
struct ArrangeAccountsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    private var shown: [Account] { store.ledger.accounts.filter { !$0.isHidden } }
    private var hidden: [Account] { store.ledger.accounts.filter(\.isHidden) }

    var body: some View {
        List {
            Section {
                ForEach(shown) { row($0) }.onMove(perform: move)
            } footer: {
                Text(shown.isEmpty ? "No accounts yet. Tap + to add one." : "Hold and drag to change the order on Home. Swipe left to hide one from Home and its totals.")
            }
            if !store.ledger.groups.isEmpty {
                Section("Shared limits") {
                    ForEach(store.ledger.groups) { group in
                        Button { router.sheet = .limitGroup(group) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(group.name).textStyle(.row).foregroundStyle(Color.textPrimary)
                                    Text(store.ledger.cards(in: .limitGroup(group.id)).map(\.name).formatted(.list(type: .and)))
                                        .textStyle(.label).foregroundStyle(Color.textSecondary)
                                }
                                Spacer()
                                Text(group.limit.formatted()).textStyle(.row).foregroundStyle(Color.textSecondary)
                            }
                        }
                        .listRowBackground(Color.card)
                    }
                }
            }
            if !hidden.isEmpty { Section("Hidden") { ForEach(hidden) { row($0) } } }
        }
        .scrollContentBackground(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Accounts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            EditButton()
            Button("Add account", systemImage: "plus") { router.sheet = .account(nil) }
        }
    }

    private func row(_ account: Account) -> some View {
        Button { router.sheet = .account(account) } label: {
            HStack(spacing: 12) {
                IconTile(symbol: account.group.symbol, color: account.group.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name).textStyle(.row).foregroundStyle(Color.textPrimary)
                    Text(account.owner == .family ? "\(account.group.title), family" : account.group.title).textStyle(.label).foregroundStyle(Color.textSecondary)
                }
            }
            .frame(minHeight: 44)
        }
        .listRowBackground(Color.card)
        .swipeActions {
            Button(account.isHidden ? "Show" : "Hide") { attempt { try store.setHidden(!account.isHidden, accountID: account.id) } }
                .tint(account.isHidden ? .accent : .gray)
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var order = shown.map(\.id)
        order.move(fromOffsets: source, toOffset: destination)
        attempt { try store.reorder(order + hidden.map(\.id)) }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { router.say(error.localizedDescription) }
    }
}
