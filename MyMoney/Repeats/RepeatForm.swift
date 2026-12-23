import MoneyCore
import MoneyStorage
import SwiftUI

/// How often an entry comes back, and when the next one is.
struct RepeatForm: View {
    @Environment(\.dismiss) private var dismiss
    let buttonTitle: String
    /// The next one can't be on this day or before it.
    let after: Day
    /// The day of the next one with these choices.
    let next: (RepeatTerms) -> Day
    /// Nil when there is nothing to take back.
    var onNone: (() -> Void)?
    let onDone: (RepeatTerms) throws -> Void
    @State var terms: RepeatTerms

    var body: some View {
        FormSheet(title: "Repeat", buttonTitle: buttonTitle, edited: [terms], save: { try onDone(terms) }) {
            // First, so that it stays in view while choosing how often.
            FormField(label: "Next one", hint: "It adds itself on that day. You can change or delete each one.") {
                DatePicker("Next one", selection: nextDay, in: after.adding(days: 1).date()..., displayedComponents: .date).labelsHidden()
            }
            VStack(spacing: 0) {
                ForEach(Frequency.allCases, id: \.self) { frequency in
                    CheckRow(title: frequency.title, isOn: terms.frequency == frequency) { terms.frequency = frequency }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .card(padding: 0)
            if let onNone {
                Button("Don't repeat") { onNone(); dismiss() }.buttonStyle(.pill(.secondary))
            }
        }
    }

    /// Follows from the entry's own day until the user picks another one.
    private var nextDay: Binding<Date> {
        Binding { next(terms).date() } set: { date in
            let day = Day(date), usual = next(RepeatTerms(terms.frequency))
            terms.next = day == usual ? nil : day
        }
    }
}

/// Makes an entry that is there already repeat.
struct RepeatEntryForm: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let entry: LedgerEntry

    var body: some View {
        RepeatForm(buttonTitle: "Save", after: max(entry.day, store.today), next: { rule($0).next }, onDone: save, terms: RepeatTerms())
    }

    private func rule(_ terms: RepeatTerms) -> RepeatRule { RepeatRule(repeating: entry, terms, today: store.today) }

    private func save(_ terms: RepeatTerms) throws {
        let rule = rule(terms), undo = store.undo(ofRepeat: rule.id)
        try store.save(rule)
        router.say("Next one: \(rule.next.title(today: store.today))") { router.attempt { try store.send(undo) } }
    }
}
