import MoneyCore
import MoneyStorage
import SwiftUI

/// The user's main categories: tap one to see what is inside, drag to reorder.
struct CategoriesView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @State private var kind = CategoryKind.expense

    private var shown: [MoneyCategory] { store.categories.main(kind) }

    var body: some View {
        Group {
            if store.categories.all.isEmpty { empty } else { list }
        }
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Categories")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if shown.count > 1 { EditButton() }
            Button("Add category", systemImage: "plus", action: add)
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            SegmentedPill(options: CategoryKind.allCases, selection: $kind) { $0.title }
                .padding(.horizontal, Metrics.margin).padding(.vertical, 8)
            List {
                Section {
                    ForEach(shown) { category in
                        CategoryRow(category: category, detail: detail(category), opensPage: true) { router.path.append(.category(category.id)) }
                    }
                    .onMove { source, destination in
                        var order = shown.map(\.id)
                        order.move(fromOffsets: source, toOffset: destination)
                        router.attempt { try store.reorder(categoryIDs: order) }
                    }
                } footer: {
                    Text(shown.isEmpty ? "No \(kind.title.lowercased()) categories yet. Tap + to add one." : "Tap one to edit it or add sub-categories. Hold and drag to change the order.")
                }
            }
            .contentMargins(.top, 8, for: .scrollContent)
            .scrollContentBackground(.hidden)
        }
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Text("Make your own categories").textStyle(.title).foregroundStyle(Color.textPrimary)
            Text("Give each one a name and an emoji, with sub-categories inside. Or begin with a starter set and change anything in it.")
                .textStyle(.body).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
            Button("Add a category", action: add).buttonStyle(.pill()).padding(.top, 14)
            Button("Use the starter set") { router.attempt { try store.addStarterCategories() } }
                .textStyle(.row).foregroundStyle(Color.accentText).frame(minHeight: 44)
        }
        .padding(.horizontal, Metrics.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func add() { router.sheet = .category(MoneyCategory(name: "", kind: kind), isNew: true) }

    private func detail(_ category: MoneyCategory) -> String? {
        let names = store.categories.subcategories(of: category.id).map(\.name)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }
}

/// One main category and its sub-categories.
struct CategoryPage: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let categoryID: UUID

    var body: some View {
        let shown = store.categories.subcategories(of: categoryID)
        List {
            if let category = store.categories[categoryID] {
                Section {
                    VStack(spacing: 10) {
                        CategoryIcon(category: category, side: 72)
                        Text(category.name).textStyle(.number).foregroundStyle(Color.textPrimary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    .listRowBackground(Color.clear)
                }
                Section {
                    ForEach(shown) { item in
                        CategoryRow(category: item) { router.sheet = .category(item, isNew: false) }
                    }
                    .onMove { source, destination in
                        var order = shown.map(\.id)
                        order.move(fromOffsets: source, toOffset: destination)
                        router.attempt { try store.reorder(categoryIDs: order) }
                    }
                    Button {
                        router.sheet = .category(MoneyCategory(name: "", kind: category.kind, parentID: category.id), isNew: true)
                    } label: {
                        Label("Add sub-category", systemImage: "plus").textStyle(.row).foregroundStyle(Color.accentText).frame(minHeight: 44)
                    }
                    .listRowBackground(Color.card)
                } header: {
                    Text("Sub-categories")
                } footer: {
                    if shown.count > 1 { Text("Tap one to edit it. Hold and drag to change the order.") }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let category = store.categories[categoryID] {
                Button("Edit") { router.sheet = .category(category, isNew: false) }
            }
        }
    }
}

private struct CategoryRow: View {
    let category: MoneyCategory
    var detail: String?
    var opensPage = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                CategoryIcon(category: category)
                VStack(alignment: .leading, spacing: 2) {
                    Text(category.name).textStyle(.row).foregroundStyle(Color.textPrimary)
                    if let detail { Text(detail).textStyle(.label).foregroundStyle(Color.textSecondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if opensPage {
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textLargeMuted).accessibilityHidden(true)
                }
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .listRowBackground(Color.card)
    }
}

/// A category's emoji, its parent's, or the first letter of its name.
struct CategoryIcon: View {
    @Environment(MoneyStore.self) private var store
    let category: MoneyCategory
    var side = Metrics.rowIcon

    var body: some View {
        EmojiTile(text: store.categories.emoji(for: category) ?? category.name.prefix(1).uppercased(), side: side)
    }
}
