import MoneyCore
import MoneyStorage
import SwiftUI

/// Fills in the add screen from something that was added before.
struct QuickAddView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    private static let starTip = "To keep something here with its amount, open the entry and tap Star."

    let onPick: (EntryTemplate) -> Void
    @State private var text = ""
    @State private var quick: QuickAdd?
    @FocusState private var isTyping: Bool

    var body: some View {
        let query = EntryQuery(text: text), found = quick?.results(for: text) ?? (stars: [], entries: [])
        VStack(spacing: 0) {
            SheetHeader(title: "Quick add")
            SearchField(label: "Find something you added before", text: $text, isTyping: $isTyping)
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 6)
            List {
                section("Starred", found.stars) { star in
                    row(star.entry, amount: star.entry.amount)
                        .swipeActions { Button("Remove") { remove(star) }.tint(Color.danger) }
                }
                section(query.isEmpty ? "Often used" : "Added before", found.entries.map(Used.init)) { row($0.entry, amount: nil) }
                if query.isEmpty, store.stars.isEmpty, !found.entries.isEmpty {
                    Text(Self.starTip).textStyle(.label).foregroundStyle(Color.textSecondary)
                        .listRowInsets(EdgeInsets(top: 12, leading: Metrics.margin, bottom: 12, trailing: Metrics.margin))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.appBackground)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .overlay(alignment: .top) { if quick != nil, found.stars.isEmpty, found.entries.isEmpty { nothing(query).padding(.top, 40) } }
        }
        .environment(\.typedSearch, query)
        .showsMessages()
        .onChange(of: store.changes, initial: true) {
            quick = QuickAdd(ledger: store.ledger, categories: store.categories, stars: store.stars, today: store.today)
        }
    }

    /// Two suggestions are never the same, so what it adds can stand for the row.
    private struct Used: Identifiable {
        let entry: EntryTemplate
        var id: EntryTemplate { entry }
    }

    @ViewBuilder private func section<Item: Identifiable>(_ title: String, _ items: [Item], @ViewBuilder row: @escaping (Item) -> some View) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { item in
                    row(item)
                        .listRowInsets(EdgeInsets(top: 0, leading: Metrics.margin, bottom: 0, trailing: Metrics.margin))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.appBackground)
                }
            } header: {
                Text(title).textStyle(.label).foregroundStyle(Color.textSecondary).textCase(nil).accessibilityAddTraits(.isHeader)
                    .listRowInsets(EdgeInsets(top: 8, leading: Metrics.margin, bottom: 4, trailing: Metrics.margin))
            }
        }
    }

    private func row(_ entry: EntryTemplate, amount: Money?) -> some View {
        Button { onPick(entry); dismiss() } label: {
            EntryRow(icon: store.icon(of: entry), title: store.title(of: entry), subtitle: subtitle(entry), amount: amount, kind: entry.kind)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Fills in the entry")
    }

    private func subtitle(_ entry: EntryTemplate) -> String {
        let category = entry.note.isEmpty ? nil : entry.categoryID.flatMap { store.categories[$0]?.name }
        return [entry.kind == .refund ? "Refund" : nil, category, store.accountNames(of: entry)].compactMap(\.self).joined(separator: ", ")
    }

    @ViewBuilder private func nothing(_ query: EntryQuery) -> some View {
        Text(query.isEmpty ? "What you add often shows up here. \(Self.starTip)" : "Nothing found in the last 90 days")
            .textStyle(.body).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center).padding(.horizontal, Metrics.margin)
    }

    private func remove(_ star: Star) {
        router.attempt {
            try store.unstar(star.id)
            router.say("Star removed") { router.attempt { try store.save(star) } }
        }
    }
}
