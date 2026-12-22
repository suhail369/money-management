import MoneyCore
import MoneyStorage
import SwiftUI

/// "What does your bank app show?" One tap when the app is right, or type the real figure.
struct ConfirmView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    let target: Checkpoint.Target
    @State private var calculator = Calculator()
    /// Nil until the user switches it.
    @State private var belowZero: Bool?
    @State private var pending: Set<ReviewItem.ID>?
    @State private var problem: String?

    private var account: Account? {
        if case .account(let id) = target { store.ledger.account(id) } else { nil }
    }
    private var isBalance: Bool { account.map { $0.group != .creditCard } ?? false }
    private var expected: Money? { store.ledger.figure(for: target, on: store.today) }
    private var items: [ReviewItem] { store.ledger.reviewItems(for: target, on: store.today) }
    private var unticked: Set<ReviewItem.ID> { pending ?? Set(items.filter(\.wasPending).map(\.id)) }
    private var isNegative: Bool { isBalance && (belowZero ?? expected?.isNegative ?? account?.group.isDebt ?? false) }

    /// What the bank app shows: the typed figure, or the app's own when nothing was typed.
    private var amount: Money? {
        guard !calculator.isEmpty else { return expected.map { $0 - waiting } }
        return calculator.value.map { isNegative ? -$0 : $0 }
    }
    /// Unticked entries still count on top of the bank's figure.
    private var waiting: Money { items.filter { unticked.contains($0.id) }.map(\.effect).sum() }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: store.title(for: target))
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 6) {
                        Text(question).textStyle(.body).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                        Text(display)
                            .textStyle(.bigNumber)
                            .foregroundStyle(calculator.isEmpty ? Color.textLargeMuted : .textPrimary)
                            .lineLimit(1).minimumScaleFactor(0.4)
                        Text(difference).textStyle(.label).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                        if isBalance {
                            SegmentedPill(options: [false, true], selection: Binding { isNegative } set: { belowZero = $0 }) { $0 ? "I owe this" : "I have this" }
                                .frame(maxWidth: 260).padding(.top, 8)
                        }
                    }
                    .padding(.top, 8)
                    if !items.isEmpty { review }
                }
                .padding(.horizontal, Metrics.margin)
            }
            .scrollIndicators(.hidden)
            Keypad(calculator: $calculator).padding(.horizontal, Metrics.margin)
            SaveButton(title: buttonTitle, isEnabled: amount != nil, problem: $problem, action: save)
        }
    }

    private var question: String {
        switch target {
        case .cardOwed: "How much do you owe on this card?"
        case .limitGroup: "Available limit in your bank app"
        case .account:
            if !isBalance { "Available limit in your bank app" }
            else if account?.group == .cash { "How much cash do you have?" }
            else { "Balance in your bank app" }
        }
    }

    private var display: String {
        guard calculator.isEmpty else { return "\(isNegative ? "-" : "")₹\(calculator.display)" }
        return amount?.formatted() ?? "₹0"
    }

    private var difference: String {
        guard let amount else { return calculator.isEmpty ? "Type the figure you see" : "Can't divide by zero" }
        guard let expected else { return " " }
        let change = amount + waiting - expected
        if calculator.isEmpty { return "The app's figure. Type if yours is different." }
        if change == .zero { return "Matches the app" }
        return "\((change.isNegative ? -change : change).formatted()) \(change.isNegative ? "less" : "more") than the app had"
    }

    private var buttonTitle: String {
        if amount == nil { return "Enter the amount" }
        return calculator.isEmpty ? "It's correct" : "Save"
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Already in that figure?").textStyle(.row).foregroundStyle(Color.textPrimary)
            Text("Untick anything your bank hasn't processed yet.").textStyle(.label).foregroundStyle(Color.textSecondary)
            ForEach(items) { item in
                CheckRow(title: item.entry.note.isEmpty ? "Entry" : item.entry.note, detail: item.entry.day.title(today: store.today),
                         trailing: item.effect.formatted(), isOn: !unticked.contains(item.id)) {
                    pending = unticked.symmetricDifference([item.id])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func save() throws {
        guard let amount else { return }
        try store.confirm(target, amount: amount, pending: unticked)
        router.say("\(store.title(for: target)) confirmed")
        dismiss()
    }
}
