import MoneyCore
import MoneyStorage
import SwiftUI

/// A month in short: what changed, where most of it went, and where money could be saved.
struct SummaryPage: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @State private var month: Month
    @State private var showsAllChanges = false
    @State private var showsAllSpends = false

    init(month: Month) { _month = State(initialValue: month) }

    var body: some View {
        let summary = MonthSummary(ledger: store.ledger, categories: store.categories, month: month, today: store.today)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                StepBar(title: month.title, unit: "month", hasEarlier: month > store.ledger.activityDays(today: store.today).lowerBound.inMonth,
                        hasLater: month < store.today.inMonth) { month = month.adding($0) }
                    .padding(.horizontal, -14)
                total(summary)
                if let comparison = summary.comparison { changes(comparison) }
                if let biggest = summary.biggest { spends(biggest) }
                if summary.spent != .zero { ideas(summary) }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Month summary")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: month) { (showsAllChanges, showsAllSpends) = (false, false) }
    }

    private func total(_ summary: MonthSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Spent").textStyle(.body).foregroundStyle(Color.textSecondary)
            AmountText(amount: summary.spent)
            if let comparison = summary.comparison {
                Text(comparison.text(in: month, showsPercent: true)).textStyle(.row)
                    .foregroundStyle(comparison.difference.isNegative ? Color.income : .textPrimary)
                if !comparison.isWholeMonth {
                    Text("\(month.name) isn't over, so only the same days are compared.").textStyle(.label).foregroundStyle(Color.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: What changed

    private func changes(_ comparison: MonthSummary.Comparison) -> some View {
        TitledSection(title: "What changed") {
            if comparison.changes.isEmpty {
                Text("Nothing, compared with \(comparison.earlierTitle(in: month)).").textStyle(.body).foregroundStyle(Color.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(comparison.changes.prefix(showsAllChanges ? .max : 5)) { change in
                        Button { router.path.append(.topic(change.topic, .expense, .month(month))) } label: { ChangeRow(change: change) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Shows its entries")
                    }
                    showAll(comparison.changes.count, isOn: $showsAllChanges)
                }
            }
        }
    }

    // MARK: Biggest spends

    private func spends(_ biggest: MonthSummary.Biggest) -> some View {
        TitledSection(title: "Biggest spends") {
            VStack(alignment: .leading, spacing: 8) {
                Text("The biggest 10% of your spends make up \(Text(biggest.percent).foregroundStyle(Color.textPrimary).fontWeight(.semibold)) of the total. That is \(biggest.entries.count) of \(biggest.count) spends.")
                    .textStyle(.body).foregroundStyle(Color.textSecondary)
                TickBar(fraction: biggest.share, color: .accentText)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(biggest.entries.prefix(showsAllSpends ? .max : 5)) { EntryLine(entry: $0, showsDay: true) }
                    showAll(biggest.entries.count, isOn: $showsAllSpends)
                }
            }
        }
    }

    @ViewBuilder private func showAll(_ count: Int, isOn: Binding<Bool>) -> some View {
        if count > 5, !isOn.wrappedValue {
            Button { withAnimation(.snappy) { isOn.wrappedValue = true } } label: {
                Text("Show all \(count)").textStyle(.row).foregroundStyle(Color.accentText).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Ideas

    private func ideas(_ summary: MonthSummary) -> some View {
        TitledSection(title: "Where you could save") {
            VStack(alignment: .leading, spacing: 12) {
                Text(introduction(summary)).textStyle(.body).foregroundStyle(Color.textSecondary)
                if !summary.ideas.isEmpty {
                    VStack(spacing: Metrics.cardGap) { ForEach(summary.ideas) { IdeaCard(idea: $0, month: month) } }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("This looks at subscriptions, and at categories that end your no-spend streak. What you need, such as rent and bills, is left out.")
                        .textStyle(.label).foregroundStyle(Color.textSecondary)
                    Button { router.path.append(.streakSwitches) } label: {
                        Text("Choose the categories").textStyle(.label).fontWeight(.medium).foregroundStyle(Color.accentText).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func introduction(_ summary: MonthSummary) -> String {
        if !summary.knowsUsual { return "Ideas appear once there are three full months to compare with." }
        return summary.ideas.isEmpty ? "No ideas for \(month.name). What you buy often didn't cost much more than usual." : "What each could save in a month, going by your own earlier months."
    }
}

private struct ChangeRow: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    let change: MonthSummary.Change

    var body: some View {
        HStack(spacing: 12) {
            TopicIcon(topic: change.topic)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) { name; amount }
                Spacer(minLength: 0)
            } else {
                name
                Spacer(minLength: 4)
                amount
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(change.topic.title(in: store)).textStyle(.row).foregroundStyle(Color.textPrimary)
            Text(details).textStyle(.label).foregroundStyle(Color.textSecondary).accessibilityLabel(details.replacing("\n", with: ", "))
        }
        .multilineTextAlignment(.leading)
    }

    private var details: String {
        let amounts = "\(change.before.rounded) before, now \(change.now.rounded)"
        guard let mostly = change.mostly.flatMap({ store.categories[$0]?.name }), mostly != change.topic.title(in: store) else { return amounts }
        return "\(amounts)\nMostly \(mostly)"
    }

    private var amount: some View {
        // As the two amounts next to it are shown.
        let difference = change.now.inWholeRupees - change.before.inWholeRupees
        return Text("\(difference.isNegative ? "" : "+")\(difference.rounded)").textStyle(.row).fontWeight(.semibold)
            .foregroundStyle(difference.isNegative ? Color.income : .textPrimary).fixedSize()
    }
}

private struct IdeaCard: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let idea: MonthSummary.Idea
    let month: Month

    var body: some View {
        switch idea.reason {
        case .aboveUsual(let id, let spent, let usual, let oneOffs):
            button(.category(id), .month(month)) {
                look(name(of: id), "You spent \(spent.rounded)\(soFar). Usually it is \(usual.rounded) a month.\(without(oneOffs))") { TopicIcon(topic: .category(id)) }
            }
        case .lowerBefore(let id, let spent, let lowest, let best, let oneOffs):
            button(.category(id), .month(month)) {
                look(name(of: id), "You spent \(spent.rounded)\(soFar). In \(best.year == month.year ? best.name : best.title) you managed with \(lowest.rounded).\(without(oneOffs))") {
                    TopicIcon(topic: .category(id))
                }
            }
        case .habit(let name, let topic, let times, let amount, let months):
            button(topic, .dates(months.lowerBound.firstDay, months.upperBound.lastDay)) {
                look(name, "\(times) times from \(months.lowerBound.name) to \(months.upperBound.name), \(amount.rounded) in all. Half as often would save this each month.") {
                    symbol("repeat")
                }
            }
        case .regularPayments(let payments):
            VStack(alignment: .leading, spacing: 4) {
                look("Paid every month", "At the same price for three months. Stop those you no longer use.") { symbol("calendar") }
                ForEach(payments, id: \.self) { payment in
                    button(payment.topic, .month(month)) {
                        HStack(spacing: 8) {
                            Text(payment.name).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Text(payment.amount.rounded).fixedSize()
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.textSecondary).accessibilityHidden(true)
                        }
                        .textStyle(.body).foregroundStyle(Color.textPrimary).frame(minHeight: 44).contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.leading, typeSize.isAccessibilitySize ? 0 : 46)
            }
            .card(padding: 14)
        }
    }

    private func button(_ topic: Stats.Topic, _ period: Period, @ViewBuilder label: () -> some View) -> some View {
        let isCard = if case .regularPayments = idea.reason { false } else { true }
        return Button { router.path.append(.topic(topic, .expense, period)) } label: {
            if isCard { label().card(padding: 14) } else { label() }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows its entries")
    }

    private func look(_ title: String, _ text: String, @ViewBuilder icon: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            icon()
            VStack(alignment: .leading, spacing: 3) {
                if typeSize.isAccessibilitySize {
                    Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
                    saves
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
                        Spacer(minLength: 4)
                        saves
                    }
                }
                Text(text).textStyle(.label).foregroundStyle(Color.textSecondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var saves: some View {
        Text(idea.saves.rounded).textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.accentText).fixedSize().accessibilityLabel("Could save \(idea.saves.rounded)")
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.textPrimary).frame(width: 34, height: 34)
            .background(Color.track, in: Circle()).accessibilityHidden(true)
    }

    private var soFar: String { month == store.today.inMonth && store.today < month.lastDay ? " so far" : "" }

    /// The page of a main category also shows what is inside it, so its own part says that it is only that.
    private func name(of id: UUID) -> String {
        guard let category = store.categories[id] else { return "" }
        return store.categories.subcategories(of: id).isEmpty ? category.name : "\(category.name), no sub-category"
    }

    private func without(_ oneOffs: [LedgerEntry]) -> String {
        guard let first = oneOffs.first else { return "" }
        let sum = oneOffs.map(\.amount).sum().rounded
        if oneOffs.count > 1 { return " \(oneOffs.count) one-offs, \(sum) together, are left out." }
        return first.note.isEmpty ? " One big spend of \(sum) is left out." : " \(first.note), \(sum), is a one-off and left out."
    }
}

/// The way to a month's summary, on Stats and on Home.
struct SummaryCard: View {
    @Environment(Router.self) private var router
    let summary: MonthSummary
    /// Leaves room for a button at the end.
    var isClosable = false

    var body: some View {
        Button { router.path.append(.summary(summary.month)) } label: {
            HStack(spacing: 12) {
                IconTile(symbol: "lightbulb.fill", color: .iconViolet)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(summary.month.name) summary").textStyle(.row).foregroundStyle(Color.textPrimary)
                    Text(details).textStyle(.label).foregroundStyle(Color.textSecondary).accessibilityLabel(details.replacing("\n", with: ", "))
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if !isClosable {
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textSecondary).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }

    private var details: String {
        let count = summary.ideas.count
        let ideas = count == 0 ? nil : count == 1 ? "1 idea to save" : "\(count) ideas to save"
        let lines = [summary.comparison?.text(in: summary.month), ideas].compactMap(\.self)
        return lines.isEmpty ? "Your biggest spends" : lines.joined(separator: "\n")
    }
}

/// Last month's summary, in the first week of a month. It can be closed until the next one.
struct NewSummary: View {
    @Environment(MoneyStore.self) private var store
    /// The month that was closed, such as `2026-11`.
    @AppStorage("closedSummary") private var closed = ""

    var body: some View {
        let month = store.today.inMonth.previous, name = "\(month.year)-\(month.month)"
        if store.today.day <= 7, closed != name {
            let summary = MonthSummary(ledger: store.ledger, categories: store.categories, month: month, today: store.today)
            if summary.spent > .zero {
                HStack(spacing: 0) {
                    SummaryCard(summary: summary, isClosable: true)
                    Button { withAnimation(.snappy) { closed = name } } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.textSecondary).frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close this summary")
                }
                .padding(.leading, 14).padding(.vertical, 10)
                .card(padding: 0)
            }
        }
    }
}

extension MonthSummary.Comparison {
    /// Such as `₹2,400 less than October`, or `than 1 – 23 Oct` in a month that isn't over.
    func text(in month: Month, showsPercent: Bool = false) -> String {
        guard difference != .zero else { return "The same as \(earlierTitle(in: month))" }
        let size = difference.isNegative ? -difference : difference, percent = showsPercent ? percent.map { " (\($0))" } ?? "" : ""
        return "\(size.rounded)\(percent) \(difference.isNegative ? "less" : "more") than \(earlierTitle(in: month))"
    }

    func earlierTitle(in month: Month) -> String { isWholeMonth ? month.previous.name : earlierDays.title() }
}

private extension Money {
    /// Without paise, because a summary is about the big picture.
    var rounded: String { inWholeRupees.formatted() }
}
