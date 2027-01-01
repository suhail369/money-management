import MoneyCore
import MoneyStorage
import SwiftUI

/// One bank account, wallet or other balance.
struct AccountPage: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let accountID: UUID

    var body: some View {
        if store.ledger.loan(accountID) != nil {
            LoanPage(loanID: accountID)
        } else if let account = store.ledger.account(accountID) {
            DetailPage(title: account.name, target: .account(accountID), accountIDs: [accountID], onEdit: { router.sheet = .account(account) }) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.group.isDebt ? "You owe" : "Balance").textStyle(.body).foregroundStyle(Color.textSecondary)
                    if let balance = store.ledger.balance(of: accountID, on: store.today) {
                        AmountText(amount: account.group.isDebt ? -balance : balance)
                    }
                    Text(store.confirmedLabel(.account(accountID)) ?? "Not set yet").textStyle(.label).foregroundStyle(Color.textSecondary)
                }
                Button(account.group == .loan ? "Update amount owed" : "Update balance") { router.sheet = .confirm(.account(accountID)) }.buttonStyle(.pill())
                if account.group == .loan { LoanOffer { router.sheet = .loan(store.loanForm(accountID)) } }
                if account.group != .cash { StatementLink(accountIDs: [accountID]) }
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
            bills(cards.filter { !$0.isHidden })
            ButtonPair {
                Button("Pay bill") {
                    let first = firstToPay(cards)
                    router.sheet = .payBill(cardID: first ?? cards.first?.id, isForBill: first != nil)
                }
                .buttonStyle(.pill())
                Button("Update limit") { router.sheet = .confirm(lineID.target) }.buttonStyle(.pill(.secondary))
            }
            VStack(alignment: .leading, spacing: 8) {
                if cards.count == 1, store.hasSeveralCards { ShareLimitRow(isBoxed: false) { router.sheet = .shareLimit(from: lineID) } }
                StatementLink(accountIDs: Set(cards.map(\.id)))
            }
            if case .limitGroup = lineID { members(cards) }
            emis(Set(cards.map(\.id)))
        }
    }

    private func firstToPay(_ cards: [Account]) -> UUID? {
        store.ledger.bills(on: store.today).toPay.first { bill in cards.contains { $0.id == bill.id } }?.id
    }

    /// The bill of each card, also when they share the limit. A hidden card has none.
    @ViewBuilder private func bills(_ cards: [Account]) -> some View {
        let known = Dictionary(store.ledger.bills(on: store.today).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if !cards.isEmpty { RowCard(items: cards) { card in
            let name = cards.count == 1 ? "Bill" : card.name
            if let bills = known[card.id] {
                let bill = bills.latest, warning = bills.before == nil ? nil : "Check the bill before"
                let title = cards.count == 1 ? bill.title : card.name
                switch bill.status {
                case .due: BillRow(title: title, detail: bill.dueText(today: store.today), color: bill.dueColor(today: store.today), warning: warning, amount: bill.left.formatted()) { open(card) }
                case .paid: BillRow(title: title, detail: bill.paidText, color: .income, warning: warning, amount: bill.amount.formatted()) { open(card) }
                case .nothing: BillRow(title: title, detail: "Nothing to pay. Next statement on \(bills.next.statementDay.nearTitle)", warning: warning,
                                       amount: bill.amount.isNegative ? bill.amount.formatted() : nil) { open(card) }
                }
            } else {
                BillRow(title: name, detail: "Add its statement and due day") { router.sheet = .billDays(cardID: card.id) }
            }
        } }
    }

    private func open(_ card: Account) { router.path.append(.bill(card.id)) }

    /// Those with instalments still to come.
    @ViewBuilder private func emis(_ cardIDs: Set<UUID>) -> some View {
        let running = store.ledger.plans.filter { cardIDs.contains($0.cardID) && !$0.instalments(after: store.today).isEmpty }
        if !running.isEmpty {
            TitledSection(title: "On EMI") {
                VStack(spacing: 0) { ForEach(running.sorted { $0.purchaseDay > $1.purchaseDay }) { EMILine(plan: $0) } }
            }
        }
    }

    private func edit() {
        switch lineID {
        case .account(let id): router.sheet = store.ledger.account(id).map { .account($0) }
        case .limitGroup: router.sheet = .shareLimit(from: lineID)
        }
    }

    private func figures(_ line: CreditLine) -> some View {
        VStack(spacing: 6) {
            figure("Limit", line.limit)
            figure(line.percentUsed.map { "\($0) used" } ?? "Used", line.used)
            if line.emiToCome > .zero { figure("EMI still to come", line.emiToCome) }
            figure("Dues", line.dues)
            if !line.holdsEMI {
                Text("Less of the limit is used than the EMI still to come, so your dues may be higher. Check the figure in your bank app.")
                    .textStyle(.label).foregroundStyle(Color.textSecondary).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            }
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

/// Leads to comparing a statement with these accounts.
private struct StatementLink: View {
    @Environment(Router.self) private var router
    let accountIDs: Set<UUID>

    var body: some View {
        ChoiceRow(title: "Check a statement", detail: "Finds what you forgot to add", symbol: "doc.text.magnifyingglass", color: .iconBlue) {
            router.path.append(.statement(accountIDs: accountIDs))
        }
    }
}

/// Figures on top, then everything that happened, newest first.
struct DetailPage<Top: View>: View {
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
        .toolbar {
            Button("Search", systemImage: "magnifyingglass") { router.path.append(.search(accountIDs: accountIDs)) }
            Button("Edit", action: onEdit)
        }
    }

    private var events: [Event] {
        let entries = store.ledger.activity.filter { entry in
            accountIDs.contains(entry.accountID) || entry.toAccountID.map(accountIDs.contains) ?? false
        }
        .map { (entry: $0, effect: store.ledger.effect(of: $0, on: accountIDs)) }
        // The whole price is on the limit already, so an instalment without interest changes nothing here.
        .filter { !($0.entry.isInstalment && $0.effect == .zero) }
        return (entries.map { .entry($0.entry, effect: $0.effect) }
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
                        case .entry(let entry, let effect): EntryLine(entry: entry, effect: effect)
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
}
