import MoneyCore
import MoneyStorage
import SwiftUI

/// Everything bought on EMI, with what is still to pay.
struct EMIsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let list = store.ledger.emis(on: store.today), isEmpty = list.running.isEmpty && list.finished.isEmpty
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if isEmpty {
                    EmptyState(symbol: "calendar.badge.clock", title: "Nothing on EMI", message: "Something bought on a card and paid monthly shows here, with every instalment.",
                               buttonTitle: store.cardsInUse.isEmpty ? "Add a card" : "Add an EMI purchase", action: add)
                } else {
                    totals(list)
                    if !list.running.isEmpty { TitledSection(title: "Still to pay") { LazyVStack(spacing: 12) { ForEach(list.running) { EMICard(plan: $0) } } } }
                    if !list.finished.isEmpty { TitledSection(title: "Paid off") { LazyVStack(spacing: 0) { ForEach(list.finished) { EMILine(plan: $0) } } } }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("EMIs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !isEmpty { Button("New", action: add) } }
    }

    private func totals(_ list: EMIList) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Each month").textStyle(.body).foregroundStyle(Color.textSecondary)
            AmountText(amount: list.perMonth.inWholeRupees, showsPaise: false)
            Text(list.running.isEmpty ? "Everything is paid off" : "\(list.left.inWholeRupees.formatted()) still to pay in all").textStyle(.body).foregroundStyle(Color.textSecondary)
            if list.hasFamily { Text("Without those on family cards").textStyle(.label).foregroundStyle(Color.textSecondary).padding(.top, 2) }
        }
    }

    private func add() { router.sheet = store.cardsInUse.isEmpty ? .addAccount(.creditCard) : .entry(store.ledger.emiDraft(on: store.today), isNew: true) }
}

/// One EMI that is still running. Never red, because its instalments come with the bill of the card.
private struct EMICard: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let plan: EMIPlan

    var body: some View {
        let left = plan.instalments(after: store.today), done = plan.count - left.count
        Button { router.path.append(.emi(plan.id)) } label: {
            VStack(alignment: .leading, spacing: 12) {
                PayingHeader(name: store.title(of: plan), amount: left.first?.amount ?? plan.instalmentAmount, often: "every month") { icon }
                TickBar(fraction: Double(done) / Double(plan.count), color: .accentText)
                VStack(spacing: 7) {
                    DetailLine(title: "Instalments so far", value: "\(done) of \(plan.count)")
                    DetailLine(title: "Bought", value: "\(plan.purchaseDay.title(today: store.today)) for \(plan.purchasePrice.formatted())")
                    if let next = left.first { DetailLine(title: "Next instalment", value: "\(next.amount.formatted()), \(store.text(ofComing: next.day))") }
                    if let last = left.last { DetailLine(title: "Last instalment", value: store.text(ofComing: last.day)) }
                    DetailLine(title: "Still to pay", value: left.map(\.amount).sum().formatted())
                    DetailLine(title: "Card", value: store.ledger.account(plan.cardID)?.name ?? "")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows every instalment")
    }

    @ViewBuilder private var icon: some View {
        if let category = plan.categoryID.flatMap({ store.categories[$0] }) { EmojiTile(text: store.categories.icon(for: category)) } else {
            IconTile(symbol: "calendar", color: .iconOrange, shape: .round)
        }
    }
}
