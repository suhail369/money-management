import MoneyCore
import MoneyStorage
import SwiftUI

/// Every card's bill: to pay, still to come, and paid.
struct BillsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let all = store.ledger.bills(on: store.today), due = all.toPay
        let unknown = store.cardsInUse.filter { $0.billDays == nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if store.cardsInUse.isEmpty {
                    EmptyState(symbol: "creditcard", title: "No cards yet", message: "Add a credit card to see its bills here.", buttonTitle: "Add a card") {
                        router.sheet = .account(nil)
                    }
                }
                if !all.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Still to pay").textStyle(.body).foregroundStyle(Color.textSecondary)
                        AmountText(amount: all.leftToPay)
                        if due.contains(where: { $0.card.owner == .family }) {
                            Text("Without family cards").textStyle(.label).foregroundStyle(Color.textSecondary)
                        }
                    }
                }
                section("To pay", due) { bills in
                    BillRow(due: bills, today: store.today) { open(bills) }
                }
                let empty = all.filter { $0.latest.status == .nothing }
                section("Nothing to pay", empty.filter(\.latest.amount.isNegative)) { bills in
                    BillRow(title: bills.title, detail: "Your bank owes you this", warning: warning(bills), amount: bills.latest.amount.formatted()) { open(bills) }
                }
                section("Statement not out yet", empty.filter { !$0.latest.amount.isNegative }) { bills in
                    BillRow(title: bills.title, detail: "Statement on \(bills.next.statementDay.nearTitle)", warning: warning(bills),
                            amount: "\(max(.zero, bills.next.amount).formatted()) so far") { open(bills) }
                }
                section("Paid", all.filter { $0.latest.status == .paid }) { bills in
                    BillRow(title: bills.title, detail: bills.latest.paidText, color: .income, warning: warning(bills), amount: bills.latest.amount.formatted()) { open(bills) }
                }
                section("Days not set", unknown) { card in
                    BillRow(title: card.name, detail: "Add its statement and due day") { router.sheet = .billDays(cardID: card.id) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Card bills")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !store.cardsInUse.isEmpty { Button("Days") { router.path.append(.billDays) }.accessibilityLabel("Statement and due days") } }
    }

    private func open(_ bills: CardBills) { router.path.append(.bill(bills.id)) }

    private func warning(_ bills: CardBills) -> String? { bills.before == nil ? nil : "Check the bill before" }

    @ViewBuilder private func section<Item: Identifiable>(_ title: String, _ items: [Item], @ViewBuilder row: @escaping (Item) -> some View) -> some View {
        if !items.isEmpty { TitledSection(title: title) { RowCard(items: items, row: row) } }
    }
}
