import MoneyCore
import MoneyStorage
import SwiftUI

/// Puts the bank's amount or due day in place of what the app worked out, for one bill.
struct ChangeBillForm: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let bill: Bill
    @State private var amount: Money?
    @State private var date: Date

    init(bill: Bill) {
        self.bill = bill
        _amount = State(initialValue: bill.currentAnswer.amount)
        _date = State(initialValue: bill.dueDay.date())
    }

    var body: some View {
        FormSheet(title: bill.title, buttonTitle: "Save", edited: [amount, date], save: save) {
            MoneyField(label: "Amount on the statement", hint: "Your entries add up to \(bill.counted.formatted()). Leave empty to use that.", startsEditing: true, amount: $amount)
            FormField(label: "Pay by") {
                DatePicker("Pay by", selection: $date, in: bill.statementDay.date()..., displayedComponents: .date).labelsHidden()
            }
            if bill.currentAnswer.amount != nil || bill.currentAnswer.dueDay != nil {
                Button("Use the app's amount and day") {
                    amount = nil
                    if let usual { date = usual.date() }
                }
                .buttonStyle(.pill(.secondary))
            }
        }
    }

    private var usual: Day? { store.ledger.account(bill.cardID)?.billDays?.dueDay(in: bill.month) }

    private func save() throws {
        var answer = bill.currentAnswer
        answer.amount = amount
        answer.dueDay = Day(date) == usual ? nil : Day(date)
        let undo = store.undo(of: bill)
        try store.save(answer)
        router.say("Bill changed") { router.attempt { try store.send(undo) } }
    }
}
