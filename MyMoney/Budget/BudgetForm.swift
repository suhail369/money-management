import MoneyCore
import MoneyStorage
import SwiftUI

/// Sets the monthly total, or the budget of one category and of what is inside it.
struct BudgetForm: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    /// Nil for the total.
    private let category: MoneyCategory?
    private let inside: [MoneyCategory]
    private let original: [UUID?: Money]
    @State private var amounts: [UUID?: Money]

    init(categoryID: UUID?, store: MoneyStore) {
        category = categoryID.flatMap { store.categories[$0] }
        inside = categoryID.map { store.categories.subcategories(of: $0) } ?? []
        var original: [UUID?: Money] = [:]
        for id in [categoryID] + inside.map({ Optional($0.id) }) { original[id] = store.budgets.amount(id, in: store.today.inMonth) }
        self.original = original
        _amounts = State(initialValue: original)
    }

    var body: some View {
        FormSheet(title: category.map { "\($0.name) budget" } ?? "Monthly budget", buttonTitle: "Save", edited: [amounts], save: save) {
            MoneyField(label: mainLabel, hint: lastMonth(category?.id), startsEditing: true, amount: amount(category?.id))
            if !inside.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Inside \(category?.name ?? "")").textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
                    Text("Only if you want to watch one closely.").textStyle(.label).foregroundStyle(Color.textSecondary)
                    ForEach(inside) { MoneyField(label: $0.emojiAndName, hint: lastMonth($0.id), amount: amount($0.id)) }
                }
                .padding(.top, 8)
            }
            if let tooMuch { Text(tooMuch).textStyle(.label).foregroundStyle(Color.warning).padding(.horizontal, 14) }
            Text(explanation).textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14)
            if !original.isEmpty {
                Button(original.count == 1 ? "Remove budget" : "Remove these budgets", action: remove).buttonStyle(.pill(.blocked))
            }
        }
    }

    private var mainLabel: String { inside.isEmpty ? "Each month" : "All of \(category?.name ?? ""), each month" }

    private var explanation: String {
        let when = original.isEmpty ? "It repeats every month until you change it." : "This changes \(store.today.inMonth.name) and later months. Earlier months stay as they were."
        return category == nil ? "Counts everything you spend. Transfers, card bills and family accounts don't count. \(when)" : when
    }

    /// What was spent the month before, as something to go by.
    private func lastMonth(_ id: UUID?) -> String? {
        let month = store.today.inMonth.previous
        let spent: Money? = if let id {
            store.budgetOverview(on: month.lastDay).lines.flatMap { [$0] + $0.inside }.first { $0.id == id }?.spent
        } else {
            store.ledger.spending(in: month).total
        }
        return spent.flatMap { $0 > .zero ? "You spent \($0.formatted()) in \(month.name)." : nil }
    }

    private var tooMuch: String? {
        let sum = inside.compactMap { amounts[$0.id] }.sum()
        guard let category, let whole = amounts[category.id], sum > whole else { return nil }
        return "What's inside adds up to \(sum.formatted()), more than the \(whole.formatted()) for all of \(category.name)."
    }

    private func amount(_ id: UUID?) -> Binding<Money?> {
        Binding { amounts[id] } set: { amounts[id] = $0 }
    }

    private func save() throws {
        if amounts.isEmpty, original.isEmpty { throw StoreError.amountMissing }
        try apply(amounts, message: amounts.isEmpty ? "Budget removed" : "Budget saved")
    }

    private func remove() {
        router.attempt { try apply([:], message: "Budget removed") }
        dismiss()
    }

    private func apply(_ new: [UUID?: Money], message: String) throws {
        let changed = Set(original.keys).union(new.keys).filter { original[$0] != new[$0] }
        guard !changed.isEmpty else { return }
        let old = Dictionary(uniqueKeysWithValues: changed.map { ($0, original[$0]) })
        try store.setBudgets(Dictionary(uniqueKeysWithValues: changed.map { ($0, new[$0]) }))
        router.say(message) { [store, router] in router.attempt { try store.setBudgets(old) } }
    }
}
