import MoneyCore
import MoneyStorage
import SwiftUI

/// The bills to pay first, on Home. Nothing when all are paid.
struct DueSoon: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @AppStorage("hidesBillTip") private var hidesTip = false

    var body: some View {
        let due = store.ledger.bills(on: store.today).toPay
        if !due.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Due soon").textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button { router.path.append(.bills) } label: {
                        Text(due.count > 3 ? "All \(due.count) bills" : "All bills").textStyle(.body).fontWeight(.medium).foregroundStyle(Color.accentText)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, -10)
                RowCard(items: Array(due.prefix(3))) { bills in
                    BillRow(due: bills, today: store.today) { router.path.append(.bill(bills.id)) }
                }
            }
        } else if Self.hasTip(in: store, hidesTip: hidesTip) {
            tip
        }
    }

    static func hasSomething(in store: MoneyStore, hidesTip: Bool) -> Bool {
        !store.ledger.bills(on: store.today).toPay.isEmpty || hasTip(in: store, hidesTip: hidesTip)
    }

    /// Until one card has its days.
    private static func hasTip(in store: MoneyStore, hidesTip: Bool) -> Bool {
        !hidesTip && !store.cardsInUse.isEmpty && store.cardsInUse.allSatisfy { $0.billDays == nil }
    }

    private var tip: some View {
        HStack(spacing: 0) {
            Button { router.path.append(.billDays) } label: {
                HStack(spacing: 12) {
                    IconTile(symbol: "calendar", color: .iconViolet)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Add due days to your cards").textStyle(.row).foregroundStyle(Color.textPrimary)
                        Text("See which bill is next, and get a reminder").textStyle(.label).foregroundStyle(Color.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            Button { withAnimation(.snappy) { hidesTip = true } } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.textSecondary).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close this tip")
        }
        .buttonStyle(.plain)
        .padding(.leading, 14).padding(.vertical, 8)
        .card(dashed: true, padding: 0)
    }
}

extension MoneyStore {
    /// Every card that isn't hidden.
    var cardsInUse: [Account] { ledger.accounts.filter { $0.group == .creditCard && !$0.isHidden } }
}
