import MoneyCore
import MoneyStorage
import SwiftUI

/// Adds or changes a subscription, or makes a repeating expense one.
struct SubscriptionForm: View {
    private enum Choice { case account, category }

    /// More often than weekly is no subscription. One that is there keeps what it has.
    private static let usual: [Frequency] = [.weekly, .twoWeekly, .fourWeekly, .monthly, .monthEnd, .twoMonthly, .threeMonthly, .fourMonthly, .sixMonthly, .yearly]

    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SubscriptionDraft
    @State private var choice: Choice?
    @State private var openedCategory: MoneyCategory?
    @State private var newCategory: MoneyCategory?
    @State private var newCategoryID: UUID?
    private let frequencies: [Frequency]

    init(_ draft: SubscriptionDraft) {
        _draft = State(initialValue: draft)
        frequencies = Frequency.allCases.filter { Self.usual.contains($0) || $0 == draft.frequency }
    }

    /// Nil for a new one.
    private var old: RepeatRule? { store.ledger.repeats.first { $0.id == draft.id } }

    var body: some View {
        FormSheet(title: old == nil ? "New subscription" : old?.subscription == nil ? "Make it a subscription" : "Edit subscription", buttonTitle: "Save", edited: [draft], save: save) {
            FormField(label: "Name") {
                TextField("", text: $draft.name, prompt: Text("Such as Music or Gym").foregroundStyle(Color.textSecondary)).submitLabel(.done).accessibilityLabel("Name")
            }
            MoneyField(label: "Price now", hint: "What each payment costs today, with any discount.", amount: $draft.price)
            box {
                MenuRow(title: "How often", options: frequencies, selection: $draft.frequency, name: \.title)
                DashedLine()
                date("Started", since, in: ...store.today.date())
                DashedLine()
                date("Next payment", next, in: draft.earliestNext(today: store.today).date()...)
            }
            VStack(alignment: .leading, spacing: 10) {
                box {
                    Toggle(isOn: $draft.hasDiscount.animation(.snappy)) { Text("I have a discount").textStyle(.row).foregroundStyle(Color.textPrimary) }
                        .tint(.accent).padding(.vertical, 4).frame(minHeight: 48)
                    if draft.hasDiscount {
                        DashedLine()
                        date("Full price starts", fullPriceFrom, in: min(draft.fullPriceDay(today: store.today), store.today.adding(days: 1)).date()...)
                    }
                }
                if draft.hasDiscount {
                    MoneyField(label: "Price after the discount", hint: discountHint, amount: $draft.fullPrice)
                }
            }
            box {
                pick("Paid from", store.ledger.account(draft.accountID)?.name ?? "Choose") { choose(.account) }
                DashedLine()
                pick("Category", category) { choose(.category) }
            }
            Text(explanation).textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14)
            if let old, old.subscription != nil {
                Button("Not a subscription") { keepAsRepeat(old) }.buttonStyle(.pill(.secondary))
            }
        }
        .floatingSheet(isPresented: Binding { choice != nil } set: { if !$0 { choice = nil } }) { choices }
        .sheet(item: $newCategory, onDismiss: pickNewCategory) { CategoryForm($0, isNew: true).appSheet() }
    }

    // MARK: Words

    private var category: String {
        draft.categoryID.flatMap { store.categories[$0] }.map { "\(store.categories.icon(for: $0)) \(store.categories.fullName(of: $0))" } ?? "None"
    }

    /// What it would save now, as far as it is filled in.
    private var rule: RepeatRule? { try? store.subscription(from: draft) }

    private var discountHint: String {
        guard let rule, let end = rule.discountEnd else { return "The renewal price. The app adds it from that day on." }
        return "You pay \(rule.renewalAmount.formatted()) from \(store.text(ofComing: end)) on."
    }

    private var explanation: String {
        let isToday = draft.isNew && draft.nextDay(today: store.today) == store.today
        return isToday ? "Today's payment is added to your entries when you save. Each later one adds itself on its day." : "Each payment adds itself to your entries on its day."
    }

    // MARK: Days

    private var since: Binding<Date> { Binding { draft.since.date() } set: { draft.since = Day($0) } }

    /// Follows from the day it started until the user picks another one.
    private var next: Binding<Date> {
        Binding { draft.nextDay(today: store.today).date() } set: { date in
            var usual = draft
            usual.next = nil
            draft.next = Day(date) == usual.nextDay(today: store.today) && draft.isNew ? nil : Day(date)
        }
    }

    /// The next payment after today until the user picks another day.
    private var fullPriceFrom: Binding<Date> {
        Binding { draft.fullPriceDay(today: store.today).date() } set: { draft.fullPriceFrom = Day($0) }
    }

    // MARK: Lines

    private func box(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0, content: content).padding(.vertical, 4).padding(.horizontal, 14).card(padding: 0)
    }

    private func date(_ title: String, _ day: Binding<Date>, in range: ClosedRange<Date>) -> some View {
        dateLine(title) { DatePicker(title, selection: day, in: range, displayedComponents: .date).labelsHidden() }
    }

    private func date(_ title: String, _ day: Binding<Date>, in range: PartialRangeFrom<Date>) -> some View {
        dateLine(title) { DatePicker(title, selection: day, in: range, displayedComponents: .date).labelsHidden() }
    }

    private func date(_ title: String, _ day: Binding<Date>, in range: PartialRangeThrough<Date>) -> some View {
        dateLine(title) { DatePicker(title, selection: day, in: range, displayedComponents: .date).labelsHidden() }
    }

    private func dateLine(_ title: String, @ViewBuilder picker: () -> some View) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { heading(title); Spacer(minLength: 0); picker() }
            VStack(alignment: .leading, spacing: 2) { heading(title); picker() }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 48)
    }

    private func heading(_ title: String) -> some View { Text(title).textStyle(.row).foregroundStyle(Color.textPrimary) }

    private func pick(_ title: String, _ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                heading(title)
                Spacer(minLength: 8)
                Text(value).textStyle(.row).foregroundStyle(Color.accentText).multilineTextAlignment(.trailing)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textLargeMuted).accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Choosing

    /// The keyboard goes first, or else it stays over half of the choices.
    private func choose(_ new: Choice) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        (choice, openedCategory) = (new, nil)
    }

    @ViewBuilder private var choices: some View {
        switch choice {
        case .account:
            AccountPicker(title: "Paid from", selected: draft.accountID, excluded: nil) { id in (draft.accountID, choice) = (id, nil) }
        case .category:
            CategoryPicker(kind: .expense, selected: draft.categoryID, opened: $openedCategory) { id in
                (draft.categoryID, choice) = (id, nil)
            } onCreate: { category in
                choice = nil
                (newCategoryID, newCategory) = (category.id, category)
            }
        case nil: EmptyView()
        }
    }

    /// A category made from here is chosen right away.
    private func pickNewCategory() {
        guard let id = newCategoryID else { return }
        newCategoryID = nil
        if store.categories[id]?.kind == .expense { draft.categoryID = id }
    }

    // MARK: Saving

    private func save() throws {
        let rule = try store.subscription(from: draft), undo = store.undo(ofSaving: rule), isNew = old == nil
        try store.save(rule)
        router.say(isNew ? "\(rule.entry.note) added" : "Saved") { [store, router] in router.attempt { try store.send(undo) } }
    }

    /// It still adds itself, but isn't on the page any more.
    private func keepAsRepeat(_ old: RepeatRule) {
        router.attempt {
            let undo = store.undo(ofSaving: old)
            try store.save(old.withoutSubscription)
            router.say("Now an ordinary repeating entry") { [store, router] in router.attempt { try store.send(undo) } }
        }
        dismiss()
    }
}
