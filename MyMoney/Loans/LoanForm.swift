import MoneyCore
import MoneyStorage
import SwiftUI

/// Adds or changes a loan: what was borrowed, its rate and EMI, and what pays it.
struct LoanForm: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var draft: LoanDraft
    @State private var choice: PayingLines.Choice?
    /// Comes back when the switch is turned on again.
    @State private var lastPayer: UUID?

    init(_ draft: LoanDraft) {
        _draft = State(initialValue: draft)
        _lastPayer = State(initialValue: draft.payFrom)
    }

    private var hasAccount: Bool { store.ledger.account(draft.id) != nil }

    var body: some View {
        FormSheet(title: draft.isNew ? hasAccount ? "Rate and EMI" : "Add loan" : "Edit loan", buttonTitle: "Save", edited: [draft], save: save) {
            FormField(label: "Name") {
                TextField("", text: $draft.name, prompt: Text("Such as Home loan").foregroundStyle(Color.textSecondary)).submitLabel(.done).accessibilityLabel("Name")
            }
            if draft.isNew { owed } else { FigureField(target: .account(draft.id)) }
            MoneyField(label: "Disbursed", hint: "What the bank has paid out so far.", amount: $draft.disbursed)
            MoneyField(label: "Sanctioned (optional)", hint: "The whole loan the bank agreed to.", amount: $draft.sanctioned)
            RateField(label: "Interest rate", hint: draft.isNew ? nil : "Only to correct it. When your bank changes the rate, use Rate, EMI or tenure changed.", rate: $draft.rate)
            MoneyField(label: "EMI", amount: $draft.emi)
            FormBox {
                MenuRow(title: "EMI day", options: Array(0...31), selection: $draft.emiDay) { $0 == 0 ? "Choose" : $0.ordinal }
                DashedLine()
                OptionalDateLine(title: "First EMI", day: $draft.firstEMI, usual: store.today, earliest: Day(1980, 1, 1))
            }
            MonthsField(label: "Tenure left at the bank (optional)", hint: "To compare it with the closing date the app works out.", months: $draft.bankMonths)
            paying
            if !draft.isNew { removal }
        }
        .payingChoices($choice, accountID: $draft.payFrom, categoryID: $draft.categoryID, excluding: draft.id)
    }

    private var owed: some View {
        VStack(alignment: .leading, spacing: 8) {
            MoneyField(label: "You owe now", hint: "The outstanding amount in your bank app.", amount: $draft.owed)
            if Loan.asksAboutInterest(on: store.today), draft.owed != nil {
                InterestQuestion(hasInterest: Binding { draft.hasInterest ?? Loan.usuallyHasInterest(on: store.today) } set: { draft.hasInterest = $0 })
            }
        }
    }

    private var paying: some View {
        VStack(alignment: .leading, spacing: 6) {
            FormBox {
                Toggle(isOn: Binding { draft.payFrom != nil } set: { isOn in
                    withAnimation(.snappy) {
                        if let now = draft.payFrom { lastPayer = now }
                        draft.payFrom = isOn ? lastPayer ?? store.loanForm().payFrom : nil
                    }
                }) { Text("The EMI adds itself").textStyle(.row).foregroundStyle(Color.textPrimary) }
                    .tint(.accent).padding(.vertical, 4).frame(minHeight: 48)
                if draft.payFrom != nil {
                    DashedLine()
                    PayingLines(accountID: draft.payFrom, categoryID: draft.categoryID, choice: $choice)
                }
            }
            Text(draft.payFrom == nil ? "You add each EMI yourself, from the page of the loan." : "On its day, the EMI is added as spending and comes off the loan. Don't add it again yourself.")
                .textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14)
        }
    }

    private var removal: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button("Remove rate and EMI", action: removeDetails).buttonStyle(.pill(.secondary))
            Text("The account and its payments stay, without interest or a closing date. To hide or delete the account itself, go to Settings, Accounts and cards.")
                .textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14)
        }
    }

    private func save() throws {
        let wasThere = hasAccount, isNew = draft.isNew
        try store.save(draft)
        if isNew, router.path.last != .account(draft.id) { router.path.append(.account(draft.id)) }
        router.say(wasThere ? "Saved" : "\(draft.name) added")
    }

    private func removeDetails() {
        router.attempt {
            let undo = store.undo(ofLoan: draft.id)
            try store.removeLoanDetails(draft.id)
            router.say("Rate and EMI removed") { [store, router] in router.attempt { try store.send(undo) } }
        }
        dismiss()
    }
}
