import MoneyCore
import MoneyStorage
import SwiftUI

extension CategoryKind {
    /// What Stats adds up.
    var statsTitle: String { self == .expense ? "Spending" : "Income" }
    var totalTitle: String { self == .expense ? "Spent" : "Received" }
}

extension Stats.Topic {
    /// Its name, except for a note.
    @MainActor func title(in store: MoneyStore) -> String {
        switch self {
        case .category(let id): store.categories[id]?.name ?? "No category"
        case .noCategory: "No category"
        case .fees: "Transfer fees"
        case .note: "Note"
        }
    }
}

extension Stats.NoteLine {
    var title: String { name.isEmpty ? "No note" : name }
}

/// A category's emoji, or a symbol for amounts that have none.
struct TopicIcon: View {
    @Environment(MoneyStore.self) private var store
    let topic: Stats.Topic
    var side: CGFloat = 34

    var body: some View {
        if case .category(let id) = topic, let category = store.categories[id] {
            CategoryIcon(category: category, side: side)
        } else {
            Image(systemName: topic == .fees ? "arrow.left.arrow.right" : "tag").font(.system(size: side * 0.4, weight: .semibold))
                .foregroundStyle(Color.textSecondary).frame(width: side, height: side).background(Color.track, in: Circle())
                .accessibilityHidden(true)
        }
    }
}

/// A category with its part of the total.
struct TopicRow: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .footnote) private var percentWidth: CGFloat = 36
    let line: Stats.Line
    /// Instead of the category's name.
    var title: String?
    /// Its colour in the ring.
    var color: Color?

    var body: some View {
        HStack(spacing: 10) {
            if let color { RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color).frame(width: 10, height: 10).accessibilityHidden(true) }
            TopicIcon(topic: line.topic)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) { name; HStack(spacing: 14) { amount; percent } }
                Spacer(minLength: 0)
            } else {
                name
                Spacer(minLength: 4)
                percent.frame(minWidth: percentWidth, alignment: .trailing)
                amount.frame(minWidth: 89, alignment: .trailing)
            }
        }
        .frame(minHeight: 50)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var name: some View {
        Text(title ?? line.topic.title(in: store)).textStyle(.row).foregroundStyle(Color.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
    }

    private var percent: some View { Text(line.percent ?? "").textStyle(.label).foregroundStyle(Color.textSecondary).fixedSize() }

    private var amount: some View { Text(line.amount.formatted()).textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.textPrimary).fixedSize() }
}
