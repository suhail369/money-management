import MoneyCore
import MoneyStorage
import SwiftUI

/// Money that goes to a loan, once or again and again.
struct LoanPaymentForm: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @State private var draft: LoanPaymentDraft
    @State private var choice: PayingLines.Choice?

    init(_ draft: LoanPaymentDraft) { _draft = State(initialValue: draft) }

    private var loanName: String { store.ledger.account(draft.loanID)?.name ?? "Loan" }

    var body: some View {
        FormSheet(title: draft.isNew ? "Payment to \(loanName)" : draft.isEMI ? "Edit EMI" : "Edit payment", buttonTitle: "Save", edited: [draft], save: save) {
            MoneyField(label: "Amount", hint: amountHint, startsEditing: draft.isNew && draft.amount == nil, amount: $draft.amount)
            FormBox {
                if !draft.isEMI {
                    MenuRow(title: "How often", options: (draft.isNew ? [nil] : []) + Frequency.allCases, selection: $draft.frequency) { $0?.title ?? "Once" }
                    DashedLine()
                }
                DateLine(title: draft.frequency == nil ? "Date" : draft.isNew ? "First payment" : "Next payment", date: Binding { draft.first.date() } set: { draft.first = Day($0) }, range: days)
                if draft.frequency != nil, !draft.isEMI {
                    DashedLine()
                    OptionalDateLine(title: "Last payment", day: $draft.last, usual: draft.first.adding(months: 12), earliest: draft.first, none: "No end")
                }
            }
            FormBox { PayingLines(accountID: draft.accountID, categoryID: draft.categoryID, choice: $choice) }
            FormField(label: "Note") {
                TextField("", text: $draft.note, prompt: Text("\(loanName) \(draft.isEMI ? "EMI" : "extra payment")").foregroundStyle(Color.textSecondary)).submitLabel(.done).accessibilityLabel("Note")
            }
            if draft.isNew {
                AlreadyInCard(kind: .expense, day: draft.first, fromID: draft.accountID, toID: draft.loanID, isInFrom: $draft.isInAccountFigure, isInTo: $draft.isInLoanFigure)
            }
            Text(explanation).textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14)
        }
        .payingChoices($choice, accountID: $draft.accountID, categoryID: $draft.categoryID, excluding: draft.loanID)
        .onChange(of: draft.first) { resetAnswers() }
        .onChange(of: draft.accountID) { resetAnswers() }
        .onChange(of: draft.frequency) { _, frequency in
            // A repeating one begins today or later.
            if draft.isNew, frequency != nil, draft.first < store.today { draft.first = store.today }
        }
    }

    private var days: ClosedRange<Date> {
        let earliest = !draft.isNew ? store.today.adding(days: 1) : draft.frequency == nil ? Day(1980, 1, 1) : store.today
        return min(earliest, draft.first).date() ... .distantFuture
    }

    private var amountHint: String? {
        if draft.isEMI { return "The EMI your bank takes. For a new rate or tenure, use Rate, EMI or tenure changed." }
        // A repeating one is cut to what is owed by itself. What the user paid once is never changed.
        guard draft.frequency == nil, let amount = draft.amount, let owed = store.ledger.owed(on: draft.loanID, draft.first), amount > owed else { return nil }
        return owed > .zero ? "This is more than the \(owed.formatted()) you still owe." : "This loan is paid off already."
    }

    private var explanation: String {
        draft.frequency == nil ? "It counts as spending, and comes off the loan." : "Each one adds itself on its day. It counts as spending, and comes off the loan. They stop when the loan is paid off\(draft.last == nil ? "" : ", or after the last payment")."
    }

    private func resetAnswers() { (draft.isInAccountFigure, draft.isInLoanFigure) = (false, false) }

    private func save() throws {
        let undo = try store.save(draft)
        router.say(draft.isNew ? "Payment added" : "Saved") { [store, router] in router.attempt { try store.send(undo) } }
    }
}
