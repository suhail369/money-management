import MoneyCore
import MoneyStorage
import SwiftUI

/// "What does your bank app show?" One tap when the app is right, or type the real figure.
struct ConfirmView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    let target: Checkpoint.Target
    @State private var calculator: Calculator
    /// Nil until the user switches it.
    @State private var belowZero: Bool?
    @State private var pending: Set<ReviewItem.ID>?
    @State private var problem: String?
    /// Whether a loan's interest of the month is in the figure. Nil for what is usual.
    @State private var hasInterest: Bool?
    /// False when it is open on top of the account's own form.
    private let canEdit: Bool
    @State private var isEditing = false

    /// Starts with `shown` when the figure is known already.
    init(target: Checkpoint.Target, shown: Money? = nil, canEdit: Bool = true) {
        self.target = target
        self.canEdit = canEdit
        _calculator = State(initialValue: shown.map { Calculator($0.isNegative ? -$0 : $0, isReplacedByTyping: true) } ?? Calculator())
        _belowZero = State(initialValue: shown?.isNegative)
    }

    private var account: Account? {
        if case .account(let id) = target { store.ledger.account(id) } else { nil }
    }
    private var isBalance: Bool { account.map { $0.group != .creditCard } ?? false }
    private var expected: Money? { store.ledger.figure(for: target, on: store.today) }
    private var items: [ReviewItem] { store.ledger.reviewItems(for: target, on: store.today) }
    private var unticked: Set<ReviewItem.ID> { pending ?? Set(items.filter(\.wasPending).map(\.id)) }
    /// A loan is always money owed, so it needs no minus sign and no choice.
    private var isLoan: Bool { account?.group == .loan }
    /// Only around the end of a month, and only for another figure than the app's.
    private var asksAboutInterest: Bool { !calculator.isEmpty && account.map { store.ledger.loan($0.id) != nil } ?? false && Loan.asksAboutInterest(on: store.today) }
    private var isNegative: Bool { isLoan || isBalance && (belowZero ?? expected?.isNegative ?? account?.group.isDebt ?? false) }

    /// What the bank app shows: the typed figure, or the app's own when nothing was typed.
    private var amount: Money? {
        guard !calculator.isEmpty else { return expected.map { $0 - waiting } }
        return calculator.value.map { isNegative ? -$0 : $0 }
    }
    /// Unticked entries still count on top of the bank's figure.
    private var waiting: Money { items.filter { unticked.contains($0.id) }.map(\.effect).sum() }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: store.title(for: target), extra: account == nil || !canEdit ? nil : ("pencil", "Rename or delete", { isEditing = true }))
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 6) {
                        Text(question).textStyle(.body).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                        Text(display)
                            .textStyle(.bigNumber)
                            .foregroundStyle(calculator.isEmpty ? Color.textLargeMuted : .textPrimary)
                            .lineLimit(1).minimumScaleFactor(0.4)
                        Text(difference).textStyle(.label).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                        if isBalance, !isLoan {
                            SegmentedPill(options: [false, true], selection: Binding { isNegative } set: { choose(owed: $0) }) { $0 ? "I owe this" : "I have this" }
                                .frame(maxWidth: 260).padding(.top, 8)
                        }
                    }
                    .padding(.top, 8)
                    if asksAboutInterest { InterestQuestion(hasInterest: Binding { hasInterest ?? Loan.usuallyHasInterest(on: store.today) } set: { hasInterest = $0 }) }
                    if !items.isEmpty { review }
                    // Before the first figure, because a card that shares needs none of its own.
                    if let account, account.group == .creditCard, canEdit, expected == nil, store.hasSeveralCards {
                        ShareLimitRow { router.sheet = .shareLimit(from: .account(account.id)) }
                    }
                }
                .padding(.horizontal, Metrics.margin)
            }
            .scrollIndicators(.hidden)
            Keypad(calculator: $calculator).padding(.horizontal, Metrics.margin).padding(.top, 10)
            SaveButton(title: buttonTitle, isEnabled: amount != nil, problem: $problem, action: save)
        }
        .sheet(isPresented: $isEditing) { if let account { AccountForm(editing: account).appSheet() } }
    }

    private var question: String {
        switch target {
        case .cardOwed: "How much do you owe on this card?"
        case .limitGroup: "Available limit in your bank app"
        case .account:
            if !isBalance { "Available limit in your bank app" }
            else if isLoan { "How much do you owe now?" }
            else if account?.group == .cash { "How much cash do you have?" }
            else { "Balance in your bank app" }
        }
    }

    private var display: String {
        guard calculator.isEmpty else { return "\(isNegative && !isLoan ? "-" : "")₹\(calculator.display)" }
        return amount.map { (isLoan ? -$0 : $0).formatted() } ?? "₹0"
    }

    /// Switching sides changes the figure, so the app's own figure becomes the typed one.
    private func choose(owed: Bool) {
        if calculator.isEmpty, let amount { calculator = Calculator(amount.isNegative ? -amount : amount) }
        belowZero = owed
    }

    private var difference: String {
        guard let amount else { return calculator.isEmpty ? "Type the figure you see" : "Can't divide by zero" }
        guard let expected else { return " " }
        let change = amount + waiting - expected
        if calculator.isEmpty { return "The app's figure. Type if yours is different." }
        // Without the interest it can't be compared with the app's figure, which has it.
        if asksAboutInterest, let account, !(hasInterest ?? Loan.usuallyHasInterest(on: store.today)), store.ledger.figureHasInterest(account.id, on: store.today) { return "Without the month's interest" }
        if change == .zero { return "Matches the app" }
        let size = (change.isNegative ? -change : change).formatted()
        if isNegative, expected.isNegative { return "\(size) \(change.isNegative ? "more" : "less") owed than the app had" }
        return "\(size) \(change.isNegative ? "less" : "more") than the app had"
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
        let loan = account.flatMap { store.ledger.loan($0.id) }
        // The app's own figure is confirmed as it is.
        try store.confirm(target, amount: amount, pending: unticked, hasInterest: loan.map { calculator.isEmpty ? store.ledger.figureHasInterest($0.id, on: store.today) : hasInterest ?? Loan.usuallyHasInterest(on: store.today) })
        router.say("\(store.title(for: target)) \(calculator.isEmpty ? "confirmed" : "updated")")
        dismiss()
    }
}
