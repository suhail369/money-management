import MoneyCore
import MoneyStorage
import SwiftUI

/// Everything added, by day, on a calendar, or as the months of a year.
struct EntriesView: View {
    private enum Look: String, CaseIterable {
        case days, calendar, months
        var title: String { rawValue.capitalized }
    }

    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let onAdd: () -> Void
    @AppStorage("entriesLook") private var look = Look.days
    @State private var chosen: Month?
    @State private var chosenDay: Day?
    /// Months whose weeks are showing. Nil until the first tap, for this month only.
    @State private var opened: Set<Month>?
    /// The day to scroll to after coming from a week.
    @State private var target: Day?

    private var month: Month { chosen ?? store.today.inMonth }

    /// On the calendar: the day that was tapped, or today.
    private var day: Day? {
        guard look == .calendar else { return nil }
        if let chosenDay, chosenDay.inMonth == month { return chosenDay }
        return month == store.today.inMonth ? store.today : nil
    }

    var body: some View {
        if store.ledger.activity.isEmpty {
            let hasAccounts = store.ledger.accounts.contains { !$0.isHidden }
            EmptyState(symbol: "list.bullet", title: hasAccounts ? "Nothing here yet" : "Add an account first",
                       message: "What you spend and receive shows up here, day by day.",
                       buttonTitle: hasAccounts ? "Add an expense" : "Add an account", action: onAdd)
                .padding(Metrics.margin)
                .frame(maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                bar
                HStack(spacing: 8) {
                    SegmentedPill(options: Look.allCases, selection: $look) { $0.title }
                    RoundButton(symbol: "magnifyingglass", label: "Search") { router.path.append(.search()) }
                }
                .padding(.horizontal, Self.margin)
                .padding(.vertical, 8)
                ScrollViewReader { scroller in
                    ScrollView {
                        // Not lazy, because scrolling to a day needs the ones above it. A month is short enough.
                        VStack(alignment: .leading, spacing: 0) { content }.padding(.bottom, 14)
                    }
                    .scrollIndicators(.hidden)
                    .id(look)
                    .onChange(of: target) {
                        guard let target else { return }
                        scroller.scrollTo(target, anchor: .top)
                        self.target = nil
                    }
                }
            }
            .onChange(of: day, initial: true) { router.dayToAddOn = day }
            .onAppear { router.dayToAddOn = day }
            .onDisappear { router.dayToAddOn = nil }
        }
    }

    @ViewBuilder private var content: some View {
        switch look {
        case .days:
            let days = store.ledger.days(in: month), coming = store.ledger.stillToCome(after: store.today)
            totals(days)
            if month == store.today.inMonth, coming.count > 0 { ComingLine(coming: coming).padding(.horizontal, Self.margin).padding(.bottom, 6) }
            if days.isEmpty {
                Text("Nothing in \(month.title)").textStyle(.body).foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity).padding(.top, 60)
            }
            ForEach(days) { group in
                VStack(alignment: .leading, spacing: 0) {
                    Color.track.frame(height: 8)
                    DaySection(group: group)
                }
                .id(group.day)
            }
        case .calendar:
            let days = store.ledger.days(in: month)
            totals(days)
            CalendarView(month: month, days: days, chosen: day) { chosenDay = $0 }
        case .months:
            let months = store.ledger.months(in: month.year, today: store.today)
            totals(income: months.map(\.received).sum(), spent: months.map(\.spent).sum(), hasFamily: hasFamily { $0.day.year == month.year })
            MonthsView(months: months, opened: Binding { opened ?? [store.today.inMonth] } set: { opened = $0 }, onPick: show)
        }
    }

    private var bar: some View {
        let range = store.ledger.activityDays(today: store.today), step = look == .months ? 12 : 1
        let unit = look == .months ? "year" : "month"
        let hasEarlier = look == .months ? month.year > range.lowerBound.year : month > range.lowerBound.inMonth
        let hasLater = look == .months ? month.year < range.upperBound.year : month < range.upperBound.inMonth
        return StepBar(title: look == .months ? String(month.year) : month.title, unit: unit, hasEarlier: hasEarlier, hasLater: hasLater) {
            chosen = min(max(month.adding($0 * step), range.lowerBound.inMonth), range.upperBound.inMonth)
        }
    }

    /// Goes to a week's days, or the nearest ones before it.
    private func show(_ month: Month, _ week: ClosedRange<Day>) {
        chosen = month
        look = .days
        let days = store.ledger.days(in: month).map(\.day)
        // Waits until the list of days is there.
        Task { target = days.first { $0 <= week.upperBound } ?? days.last }
    }

    /// Narrower than on other pages, because a row has three columns.
    static let margin: CGFloat = 20

    private func totals(_ days: [DayEntries]) -> some View {
        totals(income: days.map(\.received).sum(), spent: days.map(\.spent).sum(), hasFamily: hasFamily { $0.day.inMonth == month })
    }

    private func totals(income: Money, spent: Money, hasFamily: Bool) -> some View {
        VStack(spacing: 8) {
            MonthTotals(income: income, spent: spent)
            if hasFamily { Text("Family accounts aren't in these totals.").textStyle(.label).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center) }
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    private func hasFamily(where isShown: (LedgerEntry) -> Bool) -> Bool {
        store.ledger.activity.contains { isShown($0) && store.ledger.account($0.accountID)?.owner == .family }
    }
}

extension Month {
    /// Such as `December 2026`.
    var title: String { firstDay.date().formatted(.dateTime.month(.wide).year()) }
}

/// One entry outside the month's list, with its icon.
struct EntryLine: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let entry: LedgerEntry
    /// On an account's page: what it did to that account. The day is shown there too.
    var effect: Money?
    /// On a page about one category or note: which one, so that it isn't repeated. The day is shown there too.
    var topic: Stats.Topic?
    /// On a card's bill: the day is shown, and the card itself isn't repeated.
    var isOnBill = false
    /// In a list that isn't by day.
    var showsDay = false

    var body: some View {
        let category = entry.categoryID.flatMap { store.categories[$0] }
        Button { router.open(entry, in: store.ledger) } label: {
            EntryRow(icon: category.map { .emoji(store.categories.icon(for: $0)) } ?? .symbol(entry.kind.symbol, entry.kind.color),
                     title: [entry.note, category?.name ?? "", entry.details.replacingOccurrences(of: "\n", with: " "), entry.kind.title].first { !$0.isEmpty }!,
                     subtitle: subtitle(entry.note.isEmpty || category.map { .category($0.id) } == topic ? nil : category?.name), amount: shown.amount, kind: shown.kind,
                     repeats: store.ledger.isRepeating(entry))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the details")
    }

    private var shown: (amount: Money, kind: EntryKind) {
        // The price of something on EMI is grey like a transfer, because only its instalments are spending.
        guard let effect else { return (entry.amount, entry.isEMIPurchase ? .transfer : entry.kind) }
        return effect.isNegative ? (-effect, .expense) : (effect, .income)
    }

    private func subtitle(_ category: String?) -> String {
        let refund = entry.kind == .refund ? "Refund" : nil, emi = store.emiText(of: entry)
        if effect != nil { return [entry.day.title(today: store.today), refund, emi, entry.isInstalment ? "interest" : category].compactMap(\.self).joined(separator: ", ") }
        let fee = entry.fee > .zero ? "Fee \(entry.fee.formatted())" : nil
        let showsDay = showsDay || topic != nil || isOnBill
        let accounts = isOnBill ? entry.toAccountID.flatMap { store.ledger.account($0) }.map { "to \($0.name)" } : store.accountNames(of: entry)
        return [showsDay ? entry.day.title(today: store.today) : nil, refund, emi, category, fee, accounts].compactMap(\.self).joined(separator: ", ")
    }
}

extension Router {
    /// Opens the details, or the whole EMI it belongs to.
    func open(_ entry: LedgerEntry, in ledger: Ledger) {
        if let plan = ledger.plan(entry.emi?.planID) { path.append(.emi(plan.id)) } else { opened = entry }
    }
}

extension MoneyStore {
    /// Such as `Main Bank`, or `Main Bank to Savings`.
    func accountNames(of entry: LedgerEntry) -> String {
        [entry.accountID, entry.toAccountID].compactMap { ledger.account($0)?.name }.joined(separator: " to ")
    }
}
