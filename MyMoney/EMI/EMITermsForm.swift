import MoneyCore
import MoneyStorage
import SwiftUI

/// Over how many months something is paid off, what each month costs and when it starts.
struct EMITermsForm: View {
    private static let usualMonths = [3, 6, 9, 12, 18, 24]

    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// What is being bought, as far as it is filled in.
    let draft: EntryDraft
    /// Nil means it is not on EMI.
    let onDone: (EMITerms?) -> Void
    @State private var terms: EMITerms

    init(draft: EntryDraft, onDone: @escaping (EMITerms?) -> Void) {
        self.draft = draft
        self.onDone = onDone
        _terms = State(initialValue: draft.emi ?? EMITerms())
    }

    var body: some View {
        FormSheet(title: "EMI", buttonTitle: "Done", edited: [terms], save: save) {
            VStack(alignment: .leading, spacing: 10) {
                FormField(label: "Number of months") {
                    TextField("", text: months, prompt: Text("0").foregroundStyle(Color.textSecondary))
                        .keyboardType(.numberPad)
                        .accessibilityLabel("Number of months")
                }
                ChipRow {
                    ForEach(Self.usualMonths, id: \.self) { count in
                        ChoiceChip(title: "\(count)", isSelected: terms.count == count) { terms.count = count }
                            .accessibilityLabel("\(count) months")
                    }
                }
            }
            MoneyField(label: "Each month", hint: monthlyHint, amount: $terms.instalment)
            FormField(label: "First instalment", hint: "The day your card adds it. The others follow on the same day each month.") {
                DatePicker("First instalment", selection: firstDay, in: draft.day.date()..., displayedComponents: .date).labelsHidden()
            }
            if draft.emi != nil {
                Button("Not on EMI") { onDone(nil); dismiss() }.buttonStyle(.pill(.secondary))
            }
        }
    }

    private var months: Binding<String> {
        Binding { terms.count > 0 ? "\(terms.count)" : "" } set: { terms.count = Int($0.filter(\.isWholeNumber).prefix(3)) ?? 0 }
    }

    /// Stays a month after buying until the user picks another day.
    private var firstDay: Binding<Date> {
        let usual = draft.day.adding(months: 1)
        return Binding { (terms.firstDay ?? usual).date() } set: { terms.firstDay = Day($0) == usual ? nil : Day($0) }
    }

    private var monthlyHint: String {
        guard draft.amount > .zero, terms.count > 1 else { return "Leave it empty to split the price evenly." }
        guard let each = terms.instalment else {
            return "Empty means \(EMITerms.evenly(draft.amount, over: terms.count).formatted()), without interest. If your bank charges interest, enter its amount."
        }
        let total = each * terms.count
        return total > draft.amount ? "\(total.formatted()) in all, \((total - draft.amount).formatted()) of it interest." : "No interest."
    }

    private func save() throws {
        var whole = draft
        whole.emi = terms
        if whole.amount > .zero, whole.accountID != nil {
            _ = try store.plan(from: whole)
        } else if !(2...EMIPlan.maxCount).contains(terms.count) {
            throw StoreError.monthsMissing
        }
        onDone(terms)
    }
}
