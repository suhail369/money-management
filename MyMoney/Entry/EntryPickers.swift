import MoneyCore
import MoneyStorage
import SwiftUI

/// The user's own categories. One with sub-categories opens to show them, and can be chosen itself there.
struct CategoryPicker: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let kind: CategoryKind
    let selected: UUID?
    /// The one whose sub-categories show. The form keeps it, because a card starts again when large text makes it scroll.
    @Binding var opened: MoneyCategory?
    /// Nil means without a category.
    /// Leaves room for what is above it, and scrolls sooner.
    var shrinks = false
    var limit: CGFloat = 420
    let onPick: (UUID?) -> Void
    let onCreate: (MoneyCategory) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if store.categories.all.isEmpty {
                empty
            } else {
                FittedScroll(limit: limit, shrinks: shrinks) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 132 : shrinks ? 76 : 88), spacing: 8, alignment: .top)], spacing: 16) {
                        if let opened {
                            ForEach(store.categories.subcategories(of: opened.id)) { item in tile(item, title: item.name) { onPick(item.id) } }
                        } else {
                            ForEach(store.categories.main(kind)) { item in
                                let hasMore = !store.categories.subcategories(of: item.id).isEmpty
                                tile(item, title: item.name, hasMore: hasMore) { if hasMore { opened = item } else { onPick(item.id) } }
                            }
                        }
                        newTile
                    }
                }
            }
            if let opened {
                // The main category itself, in the place of the button that leads on.
                Button { onPick(opened.id) } label: { Text("Use \(opened.name)").lineLimit(1) }.buttonStyle(.pill())
            } else {
                Button("No category") { onPick(nil) }
                    .textStyle(.label).fontWeight(.medium).foregroundStyle(Color.textSecondary).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy(duration: 0.2), value: opened)
    }

    @ViewBuilder private var header: some View {
        if let opened {
            Button { self.opened = nil } label: {
                Label(opened.name, systemImage: "chevron.left").textStyle(.title).foregroundStyle(Color.textPrimary).frame(minHeight: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 40)
            .accessibilityLabel("\(opened.name), back to all categories")
        } else {
            Text("Category").textStyle(.title).foregroundStyle(Color.textPrimary).frame(minHeight: 24).accessibilityAddTraits(.isHeader)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Make your own, or begin with a starter set and change anything in it.").textStyle(.body).foregroundStyle(Color.textSecondary)
            Button("Make a category") { onCreate(MoneyCategory(name: "", kind: kind)) }.buttonStyle(.pill())
            Button("Use the starter set") { router.attempt { try store.addStarterCategories() } }.buttonStyle(.pill(.secondary))
        }
    }

    private func tile(_ category: MoneyCategory, title: String, hasMore: Bool = false, action: @escaping () -> Void) -> some View {
        let isSelected = category.id == selected || hasMore && selected.flatMap { store.categories[$0]?.parentID } == category.id
        return Button(action: action) {
            VStack(spacing: 6) {
                CategoryIcon(category: category, side: 52)
                    .overlay { if isSelected { Circle().strokeBorder(Color.accentText, lineWidth: 2) } }
                label(hasMore ? Text("\(title) \(Image(systemName: "chevron.right"))") : Text(title))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(hasMore ? "Shows its sub-categories" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var newTile: some View {
        Button { onCreate(MoneyCategory(name: "", kind: kind, parentID: opened?.id)) } label: {
            VStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.accentText)
                    .frame(width: 52, height: 52)
                    .overlay(Circle().strokeBorder(Color.tick, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                label(Text("New"))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(opened == nil ? "New category" : "New sub-category")
    }

    private func label(_ text: Text) -> some View {
        text.textStyle(.label).foregroundStyle(Color.textPrimary).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
    }
}

struct AccountPicker: View {
    @Environment(MoneyStore.self) private var store
    let title: String
    let selected: UUID?
    let excluded: UUID?
    var onlyCards = false
    /// Nil for all.
    var only: Set<UUID>?
    /// Leaves room for what is above it, and scrolls sooner.
    var shrinks = false
    var limit: CGFloat = 420
    let onPick: (UUID) -> Void

    var body: some View {
        // A hidden account stays choosable on an old entry that uses it.
        let accounts = store.ledger.accounts.filter { (!$0.isHidden || $0.id == selected) && $0.id != excluded && (!onlyCards || $0.group == .creditCard) && only?.contains($0.id) ?? true }
        VStack(alignment: .leading, spacing: 8) {
            Text(title).textStyle(.title).foregroundStyle(Color.textPrimary).frame(minHeight: 24).accessibilityAddTraits(.isHeader)
            if accounts.isEmpty {
                Text("A transfer needs a second account. Add one in Settings, Accounts and cards.").textStyle(.body).foregroundStyle(Color.textSecondary)
            }
            FittedScroll(limit: limit, shrinks: shrinks) {
                VStack(spacing: 0) {
                    ForEach(accounts) { account in
                        ChoiceRow(title: account.name, detail: detail(account), symbol: account.group.symbol, color: account.group.color,
                                  isSelected: account.id == selected) { onPick(account.id) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func detail(_ account: Account) -> String {
        [account.owner == .family ? "Family" : nil, store.figureText(for: account) ?? "Not set yet"].compactMap(\.self).joined(separator: ", ")
    }
}

struct DayPicker: View {
    @Environment(MoneyStore.self) private var store
    let day: Day
    let onPick: (Day) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Date").textStyle(.title).foregroundStyle(Color.textPrimary).frame(minHeight: 24).accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                ForEach([store.today, store.today.adding(days: -1)], id: \.self) { choice in
                    ChoiceChip(title: choice.title(today: store.today), isSelected: choice == day) { onPick(choice) }
                }
            }
            DatePicker("Date", selection: Binding { day.date() } set: { onPick(Day($0)) }, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// As tall as its content, up to a limit. Then it scrolls.
struct FittedScroll<Content: View>: View {
    var limit: CGFloat = 420
    /// Also scrolls when there is less room than that.
    var shrinks = false
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // Tells that there is more when a row happens to end at the edge.
        .scrollIndicatorsFlash(onAppear: true)
        .frame(minHeight: min(height, shrinks ? 120 : limit), maxHeight: min(height, limit))
    }
}

/// As tall as its one view, which gets no more room than this. A frame with a maximum would also stretch a short one.
struct AtMost: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(capped(proposal)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: capped(ProposedViewSize(bounds.size)))
    }

    private func capped(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width, height: proposal.height.map { min($0, height) })
    }
}
