import MoneyCore
import MoneyStorage
import SwiftUI

/// Income, spending and the difference, side by side.
struct MonthTotals: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let income: Money
    let spent: Money

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 8) {
                DetailLine(title: "Income", value: income.formatted())
                DetailLine(title: "Spent", value: spent.formatted())
                DetailLine(title: "Total", value: (income - spent).formatted())
            }
        } else {
            HStack(spacing: 8) {
                column("Income", income, .income)
                column("Spent", spent, .textPrimary)
                column("Total", income - spent, .textPrimary)
            }
        }
    }

    private func column(_ title: String, _ amount: Money, _ color: Color) -> some View {
        VStack(spacing: 3) {
            Text(title).textStyle(.label).foregroundStyle(Color.textSecondary)
            Text(amount.formatted()).textStyle(.row).fontWeight(.semibold).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// A day and its entries.
struct DaySection: View {
    let group: DayEntries

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DayHeader(group: group).padding(.horizontal, EntriesView.margin).padding(.vertical, 9)
            Color.cardBorder.frame(height: 1)
            ForEach(group.entries) { DayEntryRow(entry: $0).padding(.horizontal, EntriesView.margin) }
        }
    }
}

/// The date in large, its weekday, and what came in and went out that day.
struct DayHeader: View {
    @Environment(MoneyStore.self) private var store
    let group: DayEntries

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { date; Spacer(minLength: 8); totals }
            VStack(alignment: .leading, spacing: 4) { date; totals }
            VStack(alignment: .leading, spacing: 4) { date; VStack(alignment: .leading, spacing: 4) { amounts } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(group.day.title(today: store.today)), income \(group.received.formatted()), spent \(group.spent.formatted())")
        .accessibilityAddTraits(.isHeader)
    }

    private var date: some View { DayBadge(day: group.day) }

    private var totals: some View { HStack(spacing: 18) { amounts } }

    @ViewBuilder private var amounts: some View {
        // A day without income is the normal case, so its zero stays quiet.
        Text(group.received.formatted()).textStyle(.row).foregroundStyle(group.received == .zero ? Color.textSecondary : .income).fixedSize()
        Text(group.spent.formatted()).textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.textPrimary).fixedSize()
    }
}

/// The date in large, with its weekday in a small box.
struct DayBadge: View {
    let day: Day

    var body: some View {
        HStack(spacing: 8) {
            Text("\(day.day)").textStyle(.number).foregroundStyle(Color.textPrimary)
            Text(day.date().formatted(.dateTime.weekday(.abbreviated)))
                .textStyle(.caption).fontWeight(.semibold)
                .foregroundStyle(day.weekdayColor)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(background, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .fixedSize()
    }

    private var background: Color {
        switch day.weekday {
        case 6: .saturdayBackground
        case 7: .dangerBackground
        default: .track
        }
    }
}

/// One entry under its day: the category, then the note with the account below it, then the amount.
struct DayEntryRow: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.typedSearch) private var typed
    @ScaledMetric(relativeTo: .footnote) private var categoryWidth: CGFloat = 100
    @ScaledMetric(relativeTo: .footnote) private var detailsSize: CGFloat = AppTextStyle.label.size
    let entry: LedgerEntry

    var body: some View {
        Button { router.open(entry, in: store.ledger) } label: {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) { category; note; amount }
                } else {
                    HStack(spacing: 10) {
                        category.frame(width: min(categoryWidth, 126), alignment: .leading)
                        note
                        Spacer(minLength: 0)
                        amount.layoutPriority(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the details")
    }

    private var amount: some View {
        // The price of something on EMI is grey like a transfer, because only its instalments are spending.
        EntryAmount(amount: entry.amount, kind: entry.isEMIPurchase ? .transfer : entry.kind)
    }

    // MARK: Category

    private var category: some View {
        let own = entry.categoryID.flatMap { store.categories[$0] }, parent = own?.parentID.flatMap { store.categories[$0] }
        return VStack(alignment: .leading, spacing: 2) {
            if let main = parent ?? own {
                name(main).lineLimit(parent == nil ? 2 : 1)
                if parent != nil, let own { name(own).lineLimit(1) }
            } else {
                Text(entry.kind == .transfer ? "Transfer" : "No category")
            }
        }
        .textStyle(.label).foregroundStyle(Color.textSecondary).minimumScaleFactor(0.85)
    }

    /// The emoji is a text of its own, so a long name never leaves it alone on a line.
    private func name(_ category: MoneyCategory) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if !category.emoji.isEmpty { Text(category.emoji).fixedSize().accessibilityHidden(true) }
            Text(category.name)
        }
    }

    // MARK: Note and account

    private var note: some View {
        let details = entry.note.isEmpty ? "" : entry.details.replacingOccurrences(of: "\n", with: " ")
        let title = [entry.note, entry.details, entry.kind.title].first { !$0.isEmpty }!
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(marked(title))\(instalment)\(RepeatSign.text(isRepeating)) \(marked(details).font(.system(size: detailsSize)).foregroundStyle(Color.textSecondary))")
                .textStyle(.row).foregroundStyle(Color.textPrimary)
                .accessibilityLabel([title, store.emiText(of: entry) ?? "", isRepeating ? "repeats" : "", details].filter { !$0.isEmpty }.joined(separator: ", "))
            Text(account).textStyle(.label).foregroundStyle(Color.textSecondary)
        }
        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
    }

    private func marked(_ text: String) -> Text { Text(AttributedString(text, marking: typed.matches(in: text))) }

    private var isRepeating: Bool { store.ledger.isRepeating(entry) }

    /// Such as ` (5/6)`.
    private var instalment: String {
        guard entry.isInstalment, let link = entry.emi, let plan = store.ledger.plan(link.planID) else { return "" }
        return " (\(link.number)/\(plan.count))"
    }

    private var account: String {
        [store.accountNames(of: entry), entry.kind == .refund ? "refund" : nil, entry.isEMIPurchase ? store.emiText(of: entry) : nil,
         entry.fee > .zero ? "fee \(entry.fee.formatted())" : nil].compactMap(\.self).joined(separator: ", ")
    }
}
