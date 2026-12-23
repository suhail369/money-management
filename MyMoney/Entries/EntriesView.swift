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
        if store.ledger.entries.isEmpty {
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
                            dayTitle(group)
                            ForEach(group.entries) { EntryLine(entry: $0) }
                        }
                    }
                    .padding(.horizontal, Metrics.margin)
                    .padding(.bottom, 14)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var monthBar: some View {
        let range = range
        return HStack {
            arrow("chevron.left", "Previous month", to: month.previous, isEnabled: month > range.lowerBound)
            Spacer()
            Text(month.title).textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
            Spacer()
            arrow("chevron.right", "Next month", to: month.next, isEnabled: month < range.upperBound)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    /// From the first entry to the last, and always this month.
    private var range: ClosedRange<Month> {
        let months = store.ledger.entries.map(\.day.inMonth) + [store.today.inMonth]
        return months.min()!...months.max()!
    }

    private func arrow(_ symbol: String, _ label: String, to month: Month, isEnabled: Bool) -> some View {
        Button { chosen = month } label: {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isEnabled ? Color.textPrimary : .tick)
                .frame(width: 44, height: 44).background(Color.track, in: Circle())
        }
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }

    private func totals(_ days: [DayEntries]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Metrics.cardGap) { totalCards(days) }
                VStack(spacing: Metrics.cardGap) { totalCards(days) }
            }
            if days.contains(where: { $0.entries.contains { store.ledger.account($0.accountID)?.owner == .family } }) {
                Text("Family accounts aren't in these totals.").textStyle(.label).foregroundStyle(Color.textSecondary)
            }
        }
        .padding(.top, 14)
    }

    @ViewBuilder private func totalCards(_ days: [DayEntries]) -> some View {
        total("Spent", days.map(\.spent).sum(), .textPrimary)
        total("Income", days.map(\.received).sum(), .income)
    }

    private func total(_ title: String, _ amount: Money, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).textStyle(.label).foregroundStyle(Color.textSecondary)
            Text(amount.formatted()).textStyle(.title).foregroundStyle(color).lineLimit(1).fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }

    private func dayTitle(_ group: DayEntries) -> some View {
        HStack {
            Text(group.day.title(today: store.today)).accessibilityAddTraits(.isHeader)
            Spacer()
            if group.spent != .zero { Text(group.spent.formatted()).accessibilityLabel("Spent \(group.spent.formatted())") }
        }
        .textStyle(.label)
        .foregroundStyle(Color.textSecondary)
        .padding(.top, 20)
    }
}

extension Month {
    /// Such as `December 2026`.
    var title: String { firstDay.date().formatted(.dateTime.month(.wide).year()) }
}

/// One entry in a list. Tapping it opens the details.
struct EntryLine: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let entry: LedgerEntry
    /// On an account's page: what it did to that account. The day is shown there too.
    var effect: Money?

    var body: some View {
        let category = entry.categoryID.flatMap { store.categories[$0] }
        Button { router.opened = entry } label: {
            EntryRow(icon: category.map { .emoji(store.categories.icon(for: $0)) } ?? .symbol(entry.kind.symbol, entry.kind.color),
                     title: entry.note.isEmpty ? category?.name ?? entry.kind.title : entry.note,
                     subtitle: subtitle(entry.note.isEmpty ? nil : category?.name), amount: shown.amount, kind: shown.kind)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the details")
    }

    private var shown: (amount: Money, kind: EntryKind) {
        guard let effect else { return (entry.amount, entry.kind) }
        return effect.isNegative ? (-effect, .expense) : (effect, .income)
    }

    private func subtitle(_ category: String?) -> String {
        let refund = entry.kind == .refund ? "Refund" : nil
        if effect != nil { return [entry.day.title(today: store.today), refund, category].compactMap(\.self).joined(separator: ", ") }
        let fee = entry.fee > .zero ? "Fee \(entry.fee.formatted())" : nil
        return [refund, category, fee, store.accountNames(of: entry)].compactMap(\.self).joined(separator: ", ")
    }
}

extension MoneyStore {
    /// Such as `Main Bank`, or `Main Bank to Savings`.
    func accountNames(of entry: LedgerEntry) -> String {
        [entry.accountID, entry.toAccountID].compactMap { ledger.account($0)?.name }.joined(separator: " to ")
    }
}
