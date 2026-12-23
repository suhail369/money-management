import MoneyCore
import MoneyStorage
import SwiftUI

/// Puts the bank's amount or due day in place of what the app worked out, for one bill.
struct ChangeBillForm: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let bill: Bill
    /// Without its sign.
    @State private var amount: Money?
    /// After a refund or an early payment the statement is below zero.
    @State private var bankOwes: Bool
    @State private var date: Date

    init(bill: Bill) {
        self.bill = bill
        let typed = bill.currentAnswer.amount
        _amount = State(initialValue: typed.map { $0.isNegative ? -$0 : $0 })
        _bankOwes = State(initialValue: (typed ?? bill.counted).isNegative)
        _date = State(initialValue: bill.dueDay.date())
    }

    var body: some View {
        FormSheet(title: bill.title, buttonTitle: "Save", edited: [amount, bankOwes, date], save: save) {
            SegmentedPill(options: [false, true], selection: $bankOwes) { $0 ? "Bank owes me" : "I owe this" }
            MoneyField(label: "Amount on the statement", hint: hint, startsEditing: true, hasMinus: bankOwes, amount: $amount)
            if !bankOwes {
                FormField(label: "Pay by") {
                    DatePicker("Pay by", selection: $date, in: bill.statementDay.date()..., displayedComponents: .date).labelsHidden()
                }
            }
            if bill.currentAnswer.amount != nil || bill.currentAnswer.dueDay != nil {
                Button("Use the app's amount and day") {
                    amount = nil
                    bankOwes = bill.counted.isNegative
                    if let usual { date = usual.date() }
                }
                .buttonStyle(.pill(.secondary))
            }
        }
    }

    /// Left empty, the app's own amount counts. That only fits when it is on the same side.
    private var canBeEmpty: Bool { bankOwes == bill.counted.isNegative }

    private var hint: String {
        canBeEmpty ? "Your entries add up to \(bill.counted.formatted()). Leave empty to use that."
            : bankOwes ? "For a statement with a minus, after a refund or paying early. There is nothing to pay then."
            : "Your entries add up to \(bill.counted.formatted())."
    }

    private var usual: Day? { store.ledger.account(bill.cardID)?.billDays?.dueDay(in: bill.month) }

    private func save() throws {
        guard amount != nil || canBeEmpty else { throw StoreError.amountMissing }
        var answer = bill.currentAnswer
        answer.amount = amount.map { bankOwes ? -$0 : $0 }
        answer.dueDay = Day(date) == usual ? nil : Day(date)
        let undo = store.undo(of: bill)
        try store.save(answer)
        router.say("Bill changed") { router.attempt { try store.send(undo) } }
    }
}
