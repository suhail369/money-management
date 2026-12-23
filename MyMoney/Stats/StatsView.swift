import MoneyCore
import MoneyStorage
import SwiftUI

/// Where the money went in a week, month, year or between two dates, and where it came from.
struct StatsView: View {
    private enum Look: String, CaseIterable { case categories, notes }

    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let onAdd: () -> Void
    /// Nil for this month.
    @State private var chosen: Period?
    @State private var kind = CategoryKind.expense
    @State private var look = Look.categories
    @AppStorage("notesMostOftenFirst") private var mostOftenFirst = false

    private var period: Period { chosen ?? .month(store.today.inMonth) }
    private var periodChoice: Binding<Period> { Binding { period } set: { chosen = $0 } }

    var body: some View {
        if store.ledger.activity.isEmpty {
            let hasAccounts = store.ledger.accounts.contains { !$0.isHidden }
            EmptyState(symbol: "chart.pie", title: hasAccounts ? "Nothing to add up yet" : "Add an account first",
                       message: "See here where your money goes, by category and by note.",
                       buttonTitle: hasAccounts ? "Add an expense" : "Add an account", action: onAdd)
                .padding(Metrics.margin)
                .frame(maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                PeriodBar(period: periodChoice)
                VStack(spacing: 8) {
                    SegmentedPill(options: Period.Unit.allCases, selection: Binding { period.unit } set: { chosen = period.changed(to: $0, today: store.today) }) { $0.title }
                    if case .dates(let first, let last) = period { DatesPicker(first: first, last: last) { chosen = $0 } }
                }
                .padding(.horizontal, EntriesView.margin)
                .padding(.vertical, 8)
                ScrollView {
                    // Lazy, because a year can have hundreds of notes.
                    LazyVStack(alignment: .leading, spacing: 0) {
                        choices.padding(.bottom, 8)
                        content(Stats(ledger: store.ledger, categories: store.categories, kind: kind))
                    }
                    .padding(.horizontal, Metrics.margin)
                    .padding(.bottom, 14)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var choices: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { looks; Spacer(minLength: 10); kinds; report }
            VStack(alignment: .leading, spacing: 4) { looks; HStack(spacing: 8) { kinds; report } }
        }
    }

    private var looks: some View {
        HStack(spacing: 18) {
            ForEach(Look.allCases, id: \.self) { item in
                Button { look = item } label: {
                    Text(item.rawValue.capitalized).textStyle(.row).fontWeight(item == look ? .semibold : .regular).lineLimit(1)
                        .foregroundStyle(item == look ? Color.textPrimary : .textSecondary).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == look ? .isSelected : [])
            }
        }
    }

    private var kinds: some View {
        Menu {
            Picker("Show", selection: $kind) { ForEach(CategoryKind.allCases, id: \.self) { Text($0.statsTitle) } }
        } label: {
            ChipLabel(title: kind.statsTitle, trailing: "chevron.down")
        }
        .accessibilityLabel("Show \(kind.statsTitle.lowercased())")
    }

    private var report: some View {
        RoundButton(symbol: "square.and.arrow.up", label: "Make a PDF report") { router.sheet = .report(period) }
    }

    @ViewBuilder private func content(_ stats: Stats) -> some View {
        let total = stats.total(in: period)
        if case .month(let month) = period, kind == .expense, total != .zero {
            SummaryCard(summary: MonthSummary(stats, categories: store.categories, month: month, today: store.today)).card(padding: 14).padding(.bottom, 12)
        }
        switch look {
        case .categories:
            categories(stats.lines(in: period), total)
            PeriodColumns(period: periodChoice) { stats.total(in: $0) }.padding(.top, 28)
            if kind == .expense, total != .zero, store.ledger.accounts.contains(where: { $0.group == .creditCard }) {
                let paid = stats.paidFrom(in: period)
                TitledSection(title: "Paid from") {
                    VStack(spacing: 10) {
                        DetailLine(title: "Banks and cash", value: paid.accounts.formatted())
                        DetailLine(title: "Cards", value: paid.cards.formatted())
                    }
                }
                .padding(.top, 24)
            }
        case .notes:
            notes(stats.notes(in: period, mostOftenFirst: mostOftenFirst), total)
        }
    }

    // MARK: Categories

    @ViewBuilder private func categories(_ lines: [Stats.Line], _ total: Money) -> some View {
        let parts = lines.compactMap(\.share), rest = parts.dropFirst(Color.chart.count).reduce(0, +)
        SplitRing(slices: Array(zip(parts, Color.chart)) + (rest > 0 ? [(rest, .chartRest)] : [])) {
            VStack(spacing: 2) {
                Text(kind.totalTitle).textStyle(.label).foregroundStyle(Color.textSecondary)
                AmountText(amount: total, style: .number, showsPaise: total.paise % 100 != 0)
            }
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        if lines.isEmpty { nothing }
        ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
            Button { router.path.append(.topic(line.topic, kind, period)) } label: {
                TopicRow(line: line, color: line.share == nil ? .clear : index < Color.chart.count ? Color.chart[index] : .chartRest)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows its entries")
        }
    }

    // MARK: Notes

    @ViewBuilder private func notes(_ notes: [Stats.NoteLine], _ total: Money) -> some View {
        if notes.isEmpty {
            nothing.padding(.top, 60)
        } else {
            let sum = Text("\(kind.totalTitle) \(Text(total.formatted()).foregroundStyle(Color.textPrimary).fontWeight(.semibold))")
                .textStyle(.body).foregroundStyle(Color.textSecondary)
            ViewThatFits(in: .horizontal) {
                HStack { sum; Spacer(minLength: 8); sorting }
                VStack(alignment: .leading, spacing: 0) { sum; sorting }
            }
            .padding(.bottom, 4)
        }
        ForEach(notes) { note in
            Button { router.path.append(.topic(note.topic, kind, period)) } label: { NoteRow(note: note) }
                .buttonStyle(.plain)
                .accessibilityHint("Shows its entries")
        }
    }

    private var sorting: some View {
        Menu {
            Picker("Sort", selection: $mostOftenFirst) {
                Text("Biggest first").tag(false)
                Text("Most often first").tag(true)
            }
        } label: {
            Label(mostOftenFirst ? "Most often" : "Biggest", systemImage: "arrow.up.arrow.down").textStyle(.label).fontWeight(.medium)
                .foregroundStyle(Color.accentText).frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(mostOftenFirst ? "Sorted by how often" : "Sorted by amount")
    }

    private var nothing: some View {
        Text("Nothing \(kind.totalTitle.lowercased()) in \(period.title)").textStyle(.body).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

private struct NoteRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let note: Stats.NoteLine

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2) { name; amount }.frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 10) { name; Spacer(minLength: 4); amount }
                }
            }
            .padding(.vertical, 6)
            .frame(minHeight: 54)
            Color.cardBorder.frame(height: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(note.title).textStyle(.row).foregroundStyle(note.name.isEmpty ? Color.textSecondary : .textPrimary)
                .lineLimit(2).multilineTextAlignment(.leading)
            Text(note.count == 0 ? "Only refunds" : note.count == 1 ? "Once" : "\(note.count) times").textStyle(.label).foregroundStyle(Color.textSecondary)
        }
    }

    private var amount: some View { Text(note.amount.formatted()).textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.textPrimary).fixedSize() }
}
