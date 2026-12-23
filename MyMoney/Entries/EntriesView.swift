import MoneyCore
import MoneyStorage
import SwiftUI

/// Everything added in one month, by day.
struct EntriesView: View {
    @Environment(MoneyStore.self) private var store
    let onAdd: () -> Void
    @State private var chosen: Month?

    private var month: Month { chosen ?? store.today.inMonth }

    var body: some View {
        if store.ledger.activity.isEmpty {
            let hasAccounts = store.ledger.accounts.contains { !$0.isHidden }
            EmptyState(symbol: "list.bullet", title: hasAccounts ? "Nothing here yet" : "Add an account first",
                       message: "What you spend and receive shows up here, day by day.",
                       buttonTitle: hasAccounts ? "Add an expense" : "Add an account", action: onAdd)
                .padding(Metrics.margin)
                .frame(maxHeight: .infinity)
        } else {
            let days = store.ledger.days(in: month)
            VStack(spacing: 0) {
                monthBar
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        totals(days)
                        if days.isEmpty {
                            Text("Nothing in \(month.title)").textStyle(.body).foregroundStyle(Color.textSecondary)
                                .frame(maxWidth: .infinity).padding(.top, 60)
                        }
                        ForEach(days) { group in
                            Color.track.frame(height: 8)
                            DayHeader(group: group).padding(.horizontal, Self.margin).padding(.vertical, 9)
                            line
                            ForEach(group.entries) { DayEntryRow(entry: $0).padding(.horizontal, Self.margin) }
                        }
                    }
                    .padding(.bottom, 14)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var monthBar: some View {
        let range = range
        return HStack {
            ArrowButton(symbol: "chevron.left", label: "Previous month", isEnabled: month > range.lowerBound) { chosen = month.previous }
            Spacer()
            Text(month.title).textStyle(.title).foregroundStyle(Color.textPrimary).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            Spacer()
            ArrowButton(symbol: "chevron.right", label: "Next month", isEnabled: month < range.upperBound) { chosen = month.next }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    /// From the first entry to the last, and always this month.
    private var range: ClosedRange<Month> {
        let months = store.ledger.activity.map(\.day.inMonth) + [store.today.inMonth]
        return months.min()!...months.max()!
    }

    /// Narrower than on other pages, because a row has three columns.
    private static let margin: CGFloat = 20

    private var line: some View { Color.cardBorder.frame(height: 1) }

    private func totals(_ days: [DayEntries]) -> some View {
        VStack(spacing: 0) {
            line
            VStack(spacing: 8) {
                MonthTotals(income: days.map(\.received).sum(), spent: days.map(\.spent).sum())
                if days.contains(where: { $0.entries.contains { store.ledger.account($0.accountID)?.owner == .family } }) {
                    Text("Family accounts aren't in these totals.").textStyle(.label).foregroundStyle(Color.textSecondary)
                }
            }
            .padding(.horizontal, Self.margin)
            .padding(.vertical, 12)
        }
        .padding(.top, 8)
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

    var body: some View {
        let category = entry.categoryID.flatMap { store.categories[$0] }
        Button { router.open(entry, in: store.ledger) } label: {
            EntryRow(icon: category.map { .emoji(store.categories.icon(for: $0)) } ?? .symbol(entry.kind.symbol, entry.kind.color),
                     title: entry.note.isEmpty ? category?.name ?? entry.kind.title : entry.note,
                     subtitle: subtitle(entry.note.isEmpty ? nil : category?.name), amount: shown.amount, kind: shown.kind)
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
        return [refund, emi, category, fee, store.accountNames(of: entry)].compactMap(\.self).joined(separator: ", ")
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
