import MoneyCore
import MoneyStorage
import SwiftUI

/// One category or note: how much, how it changed, and what is in it.
struct TopicPage: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let topic: Stats.Topic
    let kind: CategoryKind
    @State private var period: Period

    init(topic: Stats.Topic, kind: CategoryKind, period: Period) {
        (self.topic, self.kind) = (topic, kind)
        _period = State(initialValue: period)
    }

    var body: some View {
        let stats = Stats(ledger: store.ledger, categories: store.categories, kind: kind).only(topic)
        let total = stats.total(in: period), entries = stats.entries(in: period, of: topic)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                PeriodBar(period: $period).padding(.horizontal, -14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.totalTitle).textStyle(.body).foregroundStyle(Color.textSecondary)
                    AmountText(amount: total)
                }
                .accessibilityElement(children: .combine)
                PeriodColumns(period: $period) { stats.total(in: $0) }
                subcategories(stats)
                if entries.isEmpty {
                    Text("Nothing in \(period.title)").textStyle(.body).foregroundStyle(Color.textSecondary)
                } else {
                    TitledSection(title: "Entries") {
                        LazyVStack(spacing: 0) { ForEach(entries) { EntryLine(entry: $0, topic: topic) } }
                    }
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle(title(stats))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// A note's name as it is written most often in all its entries, so it stays the same in every period.
    private func title(_ stats: Stats) -> String {
        guard case .note = topic else { return topic.title(in: store) }
        let days = store.ledger.activityDays(today: store.today)
        return stats.notes(in: .dates(days.lowerBound, days.upperBound)).first?.title ?? topic.title(in: store)
    }

    @ViewBuilder private func subcategories(_ stats: Stats) -> some View {
        if case .category(let id) = topic {
            let lines = stats.subcategories(of: id, in: period)
            if !lines.isEmpty {
                TitledSection(title: "Sub-categories") {
                    VStack(spacing: 0) {
                        ForEach(lines) { line in
                            if line.topic == topic {
                                TopicRow(line: line, title: "No sub-category")
                            } else {
                                Button { router.path.append(.topic(line.topic, kind, period)) } label: { TopicRow(line: line) }
                                    .buttonStyle(.plain)
                                    .accessibilityHint("Shows its entries")
                            }
                        }
                    }
                }
            }
        }
    }
}
