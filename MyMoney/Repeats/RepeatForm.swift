import MoneyCore
import MoneyStorage
import SwiftUI

/// How often an entry comes back, when the next one is, and whether it ends.
struct RepeatForm: View {
    @Environment(\.dismiss) private var dismiss
    let buttonTitle: String
    /// The next one can't be on this day or before it.
    let after: Day
    /// The day of the next one with these choices.
    let next: (RepeatTerms) -> Day
    /// How many it adds with these choices. Nil when it has no end.
    let left: (RepeatTerms) -> Int?
    /// Nil when there is nothing to take back.
    var onNone: (() -> Void)?
    let onDone: (RepeatTerms) throws -> Void
    @State var terms: RepeatTerms

    var body: some View {
        FormSheet(title: "Repeat", buttonTitle: buttonTitle, edited: [terms], save: save) {
            // First, so that they stay in view while choosing how often.
            VStack(alignment: .leading, spacing: 8) {
                FormBox {
                    DateLine(title: "Next one", date: nextDay, range: after.adding(days: 1).date() ... .distantFuture)
                    DashedLine()
                    OptionalDateLine(title: "Last one", day: $terms.last, usual: next(terms).adding(months: 12), earliest: next(terms), none: "No end")
                }
                Text("It adds itself on its day\(times). You can change or delete each one.").textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14)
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

    /// Such as `, 12 times`, once it has an end.
    private var times: String { left(terms).map { $0 == 1 ? ", once more" : $0 > 1 ? ", \($0) times" : "" } ?? "" }

    private func save() throws {
        guard left(terms) != 0 else { throw StoreError.lastTooEarly }
        try onDone(terms)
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
        RepeatForm(buttonTitle: "Save", after: max(entry.day, store.today), next: { rule($0).next }, left: { rule($0).left }, onDone: save, terms: RepeatTerms())
    }

    private func rule(_ terms: RepeatTerms) -> RepeatRule { RepeatRule(repeating: entry, terms, today: store.today) }

    private func save(_ terms: RepeatTerms) throws {
        let rule = rule(terms), undo = store.undo(ofRepeat: rule.id)
        try store.save(rule)
        router.say("Next one: \(rule.next.title(today: store.today))") { router.attempt { try store.send(undo) } }
    }
}
