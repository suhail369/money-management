import MoneyCore
import MoneyStorage
import SwiftUI

/// The current no-spend streak, the days that need an answer, and the rewards.
struct StreakView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let report = store.streak
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                StreakHero(report: report)
                VStack(spacing: Metrics.cardGap) {
                    today(report)
                    if !report.toAnswer.isEmpty { DaysToAnswer(days: report.toAnswer.reversed(), answer: answer, addSpend: addSpend) }
                    NextReward(report: report)
                }
                StreakCalendar(report: report, today: store.today)
                RewardGrid(report: report)
                rules
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("No-spend streak")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: report.current) { old, new in new > old }
    }

    // MARK: Today

    @ViewBuilder private func today(_ report: StreakReport) -> some View {
        switch report.state(of: store.today) {
        case .noSpend:
            HStack(spacing: 12) {
                IconTile(symbol: "checkmark", color: .iconGreen)
                Text("Today is a no-spend day").textStyle(.row).foregroundStyle(Color.textPrimary)
                Spacer(minLength: 8)
                Button("Undo") { setNoSpend([store.today], false) }
                    .textStyle(.row).foregroundStyle(Color.accentText).frame(minHeight: 44)
                    .accessibilityLabel("Undo no spend today")
            }
            .card()
        case .spent:
            VStack(alignment: .leading, spacing: 4) {
                Text("Today isn't a no-spend day").textStyle(.row).foregroundStyle(Color.textPrimary)
                Text("If this spend was needed, change its category.").textStyle(.label).foregroundStyle(Color.textSecondary)
                ForEach(store.ledger.streakBreakers(on: store.today, categories: store.categories)) { EntryLine(entry: $0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        case .unanswered, .outside:
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nothing avoidable today?").textStyle(.row).foregroundStyle(Color.textPrimary)
                    Text("Needed spending, such as rent, is fine.").textStyle(.label).foregroundStyle(Color.textSecondary)
                }
                Button("No spend today") { setNoSpend([store.today], true) }.buttonStyle(.pill())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    @discardableResult
    private func setNoSpend(_ days: Set<Day>, _ isNoSpend: Bool) -> Bool {
        do {
            try withAnimation(.snappy) { try store.setNoSpend(days, isNoSpend) }
            return true
        } catch {
            router.say(error.localizedDescription)
            return false
        }
    }

    // MARK: Earlier days

    private func answer(_ days: [Day]) {
        guard setNoSpend(Set(days), true) else { return }
        router.say(days.count == 1 ? "No spend on \(days[0].title(today: store.today).inSentence)" : "No spend on \(days.count) days") {
            setNoSpend(Set(days), false)
        }
    }

    private func addSpend(_ day: Day) { router.sheet = .entry(store.ledger.draft(.expense, on: day), isNew: true) }

    // MARK: Rules

    private var rules: some View {
        TitledSection(title: "How it works") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Today counts once you tap \"No spend today\". A past day also counts when all you logged was needed. Transfers, card bills, refunds and family accounts never end a streak.")
                    .textStyle(.label).foregroundStyle(Color.textSecondary)
                ChoiceRow(title: "What ends your streak", detail: breakers, symbol: "square.grid.2x2.fill", color: .iconOrange) {
                    router.path.append(.streakSwitches)
                }
            }
        }
    }

    /// The categories that end a streak. A sub-category is named only when its main category doesn't end one.
    private var breakers: String {
        let names = store.categories.main(.expense).flatMap { main in
            main.breaksStreak ? [main.name] : store.categories.subcategories(of: main.id).filter(\.breaksStreak).map(\.name)
        }
        let more = names.count - 4
        let shown = more > 1 ? names.prefix(4) + ["\(more) more"] : names
        return (shown + [names.isEmpty ? "Anything without a category" : "anything without a category"]).formatted(.list(type: .and))
    }
}

private extension String {
    /// `Yesterday` becomes `yesterday`, but `Mon, 21 Dec` stays.
    var inSentence: String { self == "Today" || self == "Yesterday" ? lowercased() : self }
}

/// Past days nobody answered. The newest come first, because they are the easiest to remember.
private struct DaysToAnswer: View {
    @Environment(MoneyStore.self) private var store
    let days: [Day]
    let answer: ([Day]) -> Void
    let addSpend: (Day) -> Void

    private static let limit = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(days.count == 1 ? "One day needs an answer" : "\(days.count) days need an answer").textStyle(.row).foregroundStyle(Color.textPrimary)
                Text("Was anything avoidable spent?").textStyle(.label).foregroundStyle(Color.textSecondary)
            }
            ForEach(days.prefix(Self.limit), id: \.self) { day in
                DashedLine()
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { title(day); Spacer(minLength: 8); buttons(day) }
                    VStack(alignment: .leading, spacing: 8) { title(day); HStack(spacing: 8) { buttons(day) } }
                    VStack(alignment: .leading, spacing: 8) { title(day); buttons(day) }
                }
            }
            if days.count > Self.limit {
                let more = days.count - Self.limit
                Text("And \(more) earlier \(more == 1 ? "day" : "days")").textStyle(.label).foregroundStyle(Color.textSecondary)
            }
            if days.count > 1 {
                Button(days.count == 2 ? "No spend on both days" : "No spend on all \(days.count) days") { answer(days) }
                    .buttonStyle(.pill(.secondary))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func title(_ day: Day) -> some View {
        Text(day.title(today: store.today)).textStyle(.body).foregroundStyle(Color.textPrimary).lineLimit(1).fixedSize()
    }

    @ViewBuilder private func buttons(_ day: Day) -> some View {
        let name = day.title(today: store.today)
        ChipButton(icon: "checkmark", title: "No spend") { answer([day]) }.fixedSize().accessibilityLabel("No spend, \(name)")
            .accessibilityRemoveTraits(.isSelected) // The tick would add it.
        ChipButton(icon: "plus", title: "Spent") { addSpend(day) }.fixedSize().accessibilityLabel("Spent, \(name)").accessibilityHint("Adds the expense")
    }
}
