import MoneyCore
import MoneyStorage
import SwiftUI

/// One bank account, wallet or other balance.
struct AccountPage: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let accountID: UUID

    var body: some View {
        if let account = store.ledger.account(accountID) {
            DetailPage(title: account.name, target: .account(accountID), accountIDs: [accountID], onEdit: { router.sheet = .account(account) }) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.group.isDebt ? "You owe" : "Balance").textStyle(.body).foregroundStyle(Color.textSecondary)
                    if let balance = store.ledger.balance(of: accountID, on: store.today) {
                        AmountText(amount: account.group.isDebt ? -balance : balance)
                    }
                    Text(store.confirmedLabel(.account(accountID)) ?? "Not set yet").textStyle(.label).foregroundStyle(Color.textSecondary)
                }
                Button(account.group == .cash ? "Count your cash" : account.group == .loan ? "Confirm amount owed" : "Confirm balance") { router.sheet = .confirm(.account(accountID)) }.buttonStyle(.pill())
            }
        }
    }
}

/// One credit limit, with the cards that share it.
struct CreditLinePage: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let lineID: CreditLine.ID

    var body: some View {
        let cards = store.ledger.cards(in: lineID)
        DetailPage(title: store.title(of: lineID), target: lineID.target, accountIDs: Set(cards.map(\.id)), onEdit: edit) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Limit left").textStyle(.body).foregroundStyle(Color.textSecondary)
                if let line = store.ledger.creditLine(lineID, on: store.today) {
                    AmountText(amount: line.left)
                    TickBar(fraction: line.usedFraction, color: .accentText).padding(.vertical, 10)
                    figures(line)
                }
                Text(store.confirmedLabel(lineID.target) ?? "Not set yet").textStyle(.label).foregroundStyle(Color.textSecondary).padding(.top, 8)
            }
            HStack(spacing: 10) {
                Button("Pay bill") { router.sheet = .payBill(cardID: cards.first?.id) }.buttonStyle(.pill())
                Button("Confirm limit") { router.sheet = .confirm(lineID.target) }.buttonStyle(.pill(.secondary))
            }
            if case .limitGroup = lineID { members(cards) }
        }
    }

    private func edit() {
        switch lineID {
        case .account(let id): router.sheet = store.ledger.account(id).map { .account($0) }
        case .limitGroup(let id): router.sheet = store.ledger.groups.first { $0.id == id }.map { .limitGroup($0) }
        }
    }

    private func figures(_ line: CreditLine) -> some View {
        VStack(spacing: 6) {
            figure("Limit", line.limit)
            figure("Used", line.used)
            if line.emiToCome > .zero { figure("EMI still to come", line.emiToCome) }
            figure("Dues", line.dues)
        }
    }

    private func figure(_ title: String, _ amount: Money) -> some View {
        HStack {
            Text(title).foregroundStyle(Color.textSecondary)
            Spacer()
            Text(amount.formatted()).foregroundStyle(Color.textPrimary)
        }
        .textStyle(.body)
        .accessibilityElement(children: .combine)
    }

    private func members(_ cards: [Account]) -> some View {
        TitledSection(title: "Cards on this limit") {
            VStack(spacing: 0) {
                ForEach(cards) { card in
                    let owed = store.ledger.amountOwed(onGroupedCard: card.id, on: store.today)
                    HStack(spacing: 12) {
                        Button { router.sheet = .account(card) } label: {
                            HStack(spacing: 12) {
                                IconTile(symbol: card.group.symbol, color: card.group.color, shape: .round)
                                Text(card.name).textStyle(.row).foregroundStyle(Color.textPrimary).lineLimit(1)
                                Spacer(minLength: 8)
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityHint("Edits the card")
                        Button { router.sheet = .confirm(.cardOwed(card.id)) } label: {
                            Text(owed.map { "Owe \($0.formatted())" } ?? "Set dues").textStyle(.label).fontWeight(.medium)
                                .foregroundStyle(Color.accentText).frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel(owed.map { "\(card.name), owe \($0.formatted())" } ?? "Set dues for \(card.name)")
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: Metrics.rowHeight)
                }
            }
        }
    }
}

/// Figures on top, then everything that happened, newest first.
private struct DetailPage<Top: View>: View {
    private enum Event: Identifiable {
        case entry(LedgerEntry, effect: Money)
        case confirmation(Confirmation)

        var id: UUID {
            switch self {
            case .entry(let entry, _): entry.id
            case .confirmation(let confirmation): confirmation.id
            }
        }
        var moment: (Day, Date) {
            switch self {
            case .entry(let entry, _): (entry.day, entry.createdAt)
            case .confirmation(let confirmation): (confirmation.checkpoint.day, confirmation.checkpoint.at)
            }
        }
    }

    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let title: String
    let target: Checkpoint.Target
    let accountIDs: Set<UUID>
    let onEdit: () -> Void
    @ViewBuilder let top: Top
    @State private var opened: LedgerEntry?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                top
                activity
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Edit", action: onEdit) }
        .floatingSheet(isPresented: Binding { opened != nil } set: { if !$0 { opened = nil } }) {
            if let entry = opened { EntryDetail(entry: entry) { delete(entry) } }
        }
    }

    private var events: [Event] {
        let entries = store.ledger.entries.filter { entry in
            accountIDs.contains(entry.accountID) || entry.toAccountID.map(accountIDs.contains) ?? false
        }
        return (entries.map { .entry($0, effect: store.ledger.effect(of: $0, on: accountIDs)) }
            + store.confirmations(for: target).map { .confirmation($0) })
            .sorted { $0.moment > $1.moment }
    }

    @ViewBuilder private var activity: some View {
        let events = events
        if !events.isEmpty {
            TitledSection(title: "Activity") {
                LazyVStack(spacing: 0) {
                    ForEach(events) { event in
                        switch event {
                        case .entry(let entry, let effect):
                            Button { opened = entry } label: {
                                EntryRow(icon: .symbol("arrow.left.arrow.right", .iconBlack), title: entry.note.isEmpty ? "Entry" : entry.note,
                                         subtitle: entry.day.title(today: store.today), amount: effect.isNegative ? -effect : effect,
                                         kind: effect.isNegative ? .expense : .income)
                            }
                            .buttonStyle(.plain)
                        case .confirmation(let confirmation): confirmationRow(confirmation)
                        }
                    }
                }
            }
        }
    }

    private func confirmationRow(_ confirmation: Confirmation) -> some View {
        let change: String = switch confirmation.correction {
        case nil: "First figure"
        case .some(.zero): "Matched"
        case .some(let amount): "Corrected by \(amount.isNegative ? "" : "+")\(amount.formatted())"
        }
        return HStack(spacing: 12) {
            IconTile(symbol: "checkmark", color: .track, shape: .round)
            VStack(alignment: .leading, spacing: 2) {
                Text(change).textStyle(.row).foregroundStyle(Color.textPrimary)
                Text(store.confirmedLabel(on: confirmation.checkpoint.day)).textStyle(.label).foregroundStyle(Color.textSecondary)
            }
            Spacer(minLength: 8)
            Text(confirmation.checkpoint.amount.formatted()).textStyle(.row).foregroundStyle(Color.textSecondary).lineLimit(1).layoutPriority(1)
        }
        .frame(minHeight: Metrics.rowHeight)
        .accessibilityElement(children: .combine)
    }

    private func delete(_ entry: LedgerEntry) {
        opened = nil
        do {
            try store.delete(entryID: entry.id)
            router.say("Deleted") { try? store.restore(entry) }
        } catch {
            router.say(error.localizedDescription)
        }
    }
}

private struct EntryDetail: View {
    @Environment(MoneyStore.self) private var store
    let entry: LedgerEntry
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(entry.note.isEmpty ? "Entry" : entry.note).textStyle(.title).foregroundStyle(Color.textPrimary)
            AmountText(amount: entry.amount)
            VStack(alignment: .leading, spacing: 4) {
                Text([entry.accountID, entry.toAccountID].compactMap { store.ledger.account($0)?.name }.joined(separator: " to "))
                Text(entry.day.title(today: store.today))
            }
            .textStyle(.body)
            .foregroundStyle(Color.textSecondary)
            Button("Delete", action: onDelete).buttonStyle(.pill(.blocked)).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
