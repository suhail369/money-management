import MoneyCore
import MoneyStorage
import SwiftUI

extension Day {
    /// Such as `25 Jul 2023`.
    var fullTitle: String { date().formatted(.dateTime.day().month(.abbreviated).year()) }
}

extension PastSubscription {
    /// Such as `Jan 2023 to Jul 2023`.
    var period: String {
        func month(_ day: Day) -> String { day.date().formatted(.dateTime.month(.abbreviated).year()) }
        guard frequency != nil || ended != nil else { return "Paid once, \(month(since))" }
        guard let ended else { return "Started \(month(since))" }
        return ended.inMonth == since.inMonth ? month(since) : "\(month(since)) to \(month(ended))"
    }

    var facts: [(title: String, value: String)] {
        let isOnce = frequency == nil && paidUntil == nil
        let all: [(String, String?)] = [
            ("How often", frequency?.title ?? (isOnce ? "Paid once" : "Not known")), ("Started", since.fullTitle), ("Paid until", isOnce ? nil : paidUntil?.fullTitle ?? "Not known"),
            ("Cancelled", cancelled?.fullTitle ?? (isOnce ? nil : "Not known")), ("Renewal price", renewalPrice?.formatted()), ("Email", email.isEmpty ? nil : email),
        ]
        return all.compactMap { fact in fact.1.map { (fact.0, $0) } }
    }
}

/// The ones that are over, below those that are running.
struct PastSubscriptionList: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        TitledSection(title: "Past subscriptions") {
            let all = store.pastSubscriptions.lastEndedFirst
            if all.isEmpty {
                Text("One you cancel moves here, with its dates and prices. You can also add those from before.").textStyle(.body).foregroundStyle(Color.textSecondary)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(all) { past in
                        Button { router.openedPast = past } label: {
                            EntryRow(icon: icon(of: past), title: past.name, subtitle: past.price > .zero ? past.period : "Free, \(past.period)", amount: past.price > .zero ? past.price : nil, kind: .expense)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows the details")
                    }
                }
            }
            Button("Add a past one") { router.sheet = .pastSubscription(PastSubscription(name: "", since: store.today.adding(months: -12), price: .zero, frequency: .monthly), isNew: true) }
                .buttonStyle(.pill(.secondary))
        }
    }

    private func icon(of past: PastSubscription) -> EntryRow.Icon {
        past.categoryID.flatMap { store.categories[$0] }.map { .emoji(store.categories.icon(for: $0)) } ?? .symbol("clock.arrow.circlepath", .iconBlack)
    }
}

/// Everything about one that is over, floating over the screen.
struct PastSubscriptionDetail: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let past: PastSubscription

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(past.name).textStyle(.title).foregroundStyle(Color.textPrimary).padding(.trailing, 40).accessibilityAddTraits(.isHeader)
            PriceText(price: past.price)
            VStack(spacing: 8) {
                ForEach(past.facts, id: \.title) { DetailLine(title: $0.title, value: $0.value) }
                if let category = past.categoryID.flatMap({ store.categories[$0] }) { DetailLine(title: "Category", value: "\(store.categories.icon(for: category)) \(store.categories.fullName(of: category))") }
                if let account = store.ledger.account(past.accountID) { DetailLine(title: "Paid from", value: account.name) }
            }
            if !past.notes.isEmpty { Text(past.notes).textStyle(.body).foregroundStyle(Color.textPrimary) }
            VStack(spacing: 10) {
                Button("Start again") { open(.subscription(store.ledger.newSubscription(again: past, on: store.today))) }.buttonStyle(.pill(.secondary))
                HStack(spacing: 10) {
                    Button("Delete", action: delete).buttonStyle(.pill(.blocked))
                    Button("Edit") { open(.pastSubscription(past, isNew: false)) }.buttonStyle(.pill())
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func open(_ sheet: SheetPage) { (router.openedPast, router.sheet) = (nil, sheet) }

    private func delete() {
        router.openedPast = nil
        router.attempt {
            let undo = store.undo(ofPast: past.id)
            try store.deletePastSubscription(past.id)
            router.say("Deleted") { [store, router] in router.attempt { try store.send(undo) } }
        }
    }
}

/// Adds or changes one that is over. Much of it may be forgotten.
struct PastSubscriptionForm: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @State private var draft: PastSubscription
    /// Nil until something is typed.
    @State private var price: Money?
    private let isNew: Bool
    private let frequencies: [Frequency?]

    init(_ past: PastSubscription, isNew: Bool) {
        _draft = State(initialValue: past)
        _price = State(initialValue: isNew ? nil : past.price)
        self.isNew = isNew
        frequencies = [nil] + Frequency.allCases.filter { Frequency.ofSubscriptions.contains($0) || $0 == past.frequency }
    }

    var body: some View {
        FormSheet(title: isNew ? "Add a past subscription" : "Edit past subscription", buttonTitle: "Save", edited: [draft, price], save: save) {
            FormField(label: "Name") {
                TextField("", text: $draft.name, prompt: Text("Such as Music or Gym").foregroundStyle(Color.textSecondary)).submitLabel(.done).accessibilityLabel("Name")
            }
            FormBox {
                MenuRow(title: "How often", options: frequencies, selection: $draft.frequency) { $0?.title ?? "Paid once" }
                DashedLine()
                DateLine(title: "Started", date: Binding { draft.since.date() } set: { draft.since = Day($0) }, range: .distantPast ... max(store.today, draft.since).date())
                DashedLine()
                OptionalDateLine(title: "Cancelled on", day: $draft.cancelled, usual: store.today, earliest: draft.since)
                DashedLine()
                OptionalDateLine(title: "Paid until", day: $draft.paidUntil, usual: draft.cancelled ?? store.today, earliest: draft.since)
            }
            MoneyField(label: "Price", hint: "What each payment cost. Leave it empty if it was free.", amount: $price)
            MoneyField(label: "Renewal price", hint: "What it would have cost after that, if it was different.", amount: $draft.renewalPrice)
            SignUpFields(email: $draft.email, notes: $draft.notes)
        }
    }

    private func save() throws {
        var past = draft
        past.price = price ?? .zero
        if past.renewalPrice == past.price { past.renewalPrice = nil }
        let undo = store.undo(ofPast: past.id)
        try store.save(past)
        router.say(isNew ? "Added to past subscriptions" : "Saved") { [store, router] in router.attempt { try store.send(undo) } }
    }
}
