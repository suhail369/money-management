import MoneyCore
import MoneyStorage
import SwiftUI

/// The filters that open a list with more than one choice.
enum FilterList: String, Identifiable {
    case accounts, categories
    var id: Self { self }
}

/// One chip for each filter, filled in when it is on.
struct FilterChips: View {
    @Environment(MoneyStore.self) private var store
    @Binding var query: EntryQuery
    @Binding var picks: FilterList?

    var body: some View {
        ScrollViewReader { row in
            ChipRow(margin: EntriesView.margin) {
                if query.hasFilters {
                    Button { query.clearFilters() } label: { ChoiceChipLabel(symbol: "xmark", title: "Clear", isSelected: false) }
                        .accessibilityLabel("Clear filters")
                }
                Menu {
                    Picker("Dates", selection: dates) { ForEach(DateChoice.allCases, id: \.self) { Text($0.title) } }
                } label: {
                    chip("Dates", query.period.map { dates.wrappedValue == .chosen ? $0.title : dates.wrappedValue.title })
                }
                .id(Chip.dates)
                Button { picks = .accounts } label: { chip("Accounts", accounts) }.id(Chip.accounts)
                Button { picks = .categories } label: { chip("Categories", categories) }.id(Chip.categories)
                Menu {
                    Picker("Type", selection: $query.kind) {
                        Text("All types").tag(EntryKind?.none)
                        ForEach(EntryKind.allCases, id: \.self) { Text($0.plural).tag(Optional($0)) }
                    }
                } label: {
                    chip("Type", query.kind?.plural)
                }
                .id(Chip.type)
            }
            .buttonStyle(.plain)
            // "Clear" appears in front and pushes the others along, so bring the chosen one back into view.
            .onChange(of: query) { old, new in
                guard let changed = Chip.changed(from: old, to: new) else { return }
                Task { withAnimation { row.scrollTo(changed) } }
            }
        }
    }

    private func chip(_ name: String, _ choice: String?) -> some View {
        ChoiceChipLabel(title: choice ?? name, isSelected: choice != nil, trailing: "chevron.down")
            .accessibilityElement()
            .accessibilityLabel([name, choice ?? "any"].joined(separator: ", "))
            .accessibilityAddTraits(.isButton)
    }

    private var dates: Binding<DateChoice> {
        Binding { DateChoice(query.period, today: store.today) } set: { query.period = $0.period(after: query.period, today: store.today) }
    }

    private var accounts: String? {
        switch query.accountIDs.count {
        case 0: nil
        case 1: query.accountIDs.first.flatMap { store.ledger.account($0)?.name } ?? "1 account"
        case let count: "\(count) accounts"
        }
    }

    private var categories: String? {
        switch query.categoryIDs.count + (query.includesNoCategory ? 1 : 0) {
        case 0: nil
        case 1: query.includesNoCategory ? "No category" : query.categoryIDs.first.flatMap { store.categories[$0]?.name } ?? "1 category"
        case let count: "\(count) categories"
        }
    }
}

private enum Chip {
    case dates, accounts, categories, type

    static func changed(from old: EntryQuery, to new: EntryQuery) -> Chip? {
        if !new.hasFilters { return old.hasFilters ? .dates : nil }
        if old.period != new.period { return .dates }
        if old.accountIDs != new.accountIDs { return .accounts }
        if old.categoryIDs != new.categoryIDs || old.includesNoCategory != new.includesNoCategory { return .categories }
        return old.kind != new.kind ? .type : nil
    }
}

private enum DateChoice: CaseIterable {
    case any, thisMonth, lastMonth, thisYear, lastYear, chosen

    init(_ period: Period?, today: Day) {
        self = switch period {
        case nil: .any
        case let period?: [.thisMonth, .lastMonth, .thisYear, .lastYear].first { $0.period(after: nil, today: today) == period } ?? .chosen
        }
    }

    var title: String {
        switch self {
        case .any: "Any date"
        case .thisMonth: "This month"
        case .lastMonth: "Last month"
        case .thisYear: "This year"
        case .lastYear: "Last year"
        case .chosen: "Choose dates"
        }
    }

    /// Chosen dates begin with those of the filter before.
    func period(after old: Period?, today: Day) -> Period? {
        switch self {
        case .any: nil
        case .thisMonth: .month(today.inMonth)
        case .lastMonth: .month(today.inMonth.adding(-1))
        case .thisYear: .year(today.year)
        case .lastYear: .year(today.year - 1)
        case .chosen: (old ?? .month(today.inMonth)).changed(to: .dates, today: today)
        }
    }
}

private extension EntryKind {
    var plural: String {
        switch self {
        case .expense: "Expenses"
        case .income: "Income"
        case .transfer: "Transfers"
        case .refund: "Refunds"
        }
    }
}

// MARK: Lists

/// Accounts or categories to tick. The result behind it follows each tick.
struct FilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    let list: FilterList
    @Binding var query: EntryQuery
    let count: Int

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: list.rawValue.capitalized)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    switch list {
                    case .accounts: AccountTicks(query: $query)
                    case .categories: CategoryTicks(query: $query)
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            Button(query.isEmpty ? "Done" : count == 0 ? "Nothing found" : "Show \(count.entries)") { dismiss() }
                .buttonStyle(.pill())
                .padding(.horizontal, Metrics.margin)
                .padding(.top, 8)
                .padding(.bottom, 6)
        }
    }
}

private struct AccountTicks: View {
    @Environment(MoneyStore.self) private var store
    @Binding var query: EntryQuery

    var body: some View {
        let all = store.ledger.accounts
        section("Yours", all.filter { !$0.isHidden && $0.owner == .mine })
        section("Family", all.filter { !$0.isHidden && $0.owner == .family })
        section("Hidden", all.filter(\.isHidden))
    }

    @ViewBuilder private func section(_ title: String, _ accounts: [Account]) -> some View {
        if !accounts.isEmpty {
            TitledSection(title: title) {
                VStack(spacing: 0) {
                    ForEach(accounts) { account in
                        ChoiceRow(title: account.name, detail: account.group.title, symbol: account.group.symbol, color: account.group.color,
                                  isSelected: query.accountIDs.contains(account.id)) { query.accountIDs.formSymmetricDifference([account.id]) }
                    }
                }
            }
        }
    }
}

private struct CategoryTicks: View {
    @Environment(MoneyStore.self) private var store
    @Binding var query: EntryQuery
    /// Main categories whose sub-categories are showing. Nil until the first tap, for those with a chosen one inside.
    @State private var opened: Set<UUID>?

    var body: some View {
        ForEach(CategoryKind.allCases, id: \.self) { kind in
            let main = store.categories.main(kind)
            if !main.isEmpty {
                TitledSection(title: kind == .expense ? "Spending" : "Income") {
                    VStack(spacing: 0) { ForEach(main) { branch($0) } }
                }
            }
        }
        TickRow(title: "No category", detail: nil, isOn: query.includesNoCategory) { TopicIcon(topic: .noCategory, side: Metrics.rowIcon) } action: {
            query.includesNoCategory.toggle()
        }
    }

    @ViewBuilder private func branch(_ category: MoneyCategory) -> some View {
        let inside = store.categories.subcategories(of: category.id), chosen = inside.filter { query.categoryIDs.contains($0.id) }
        let isOpen = (opened ?? openedAtFirst).contains(category.id)
        HStack(spacing: 0) {
            CategoryTick(category: category, detail: chosen.isEmpty ? nil : chosen.map(\.name).joined(separator: ", "), query: $query)
            if !inside.isEmpty {
                Button { withAnimation(.snappy(duration: 0.2)) { opened = (opened ?? openedAtFirst).symmetricDifference([category.id]) } } label: {
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textSecondary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -12)
                .accessibilityLabel(isOpen ? "Hide what is in \(category.name)" : "Show what is in \(category.name)")
            }
        }
        if isOpen { ForEach(inside) { CategoryTick(category: $0, detail: nil, query: $query).padding(.leading, 28) } }
    }

    private var openedAtFirst: Set<UUID> { Set(query.categoryIDs.compactMap { store.categories[$0]?.parentID }) }
}

private struct CategoryTick: View {
    @Environment(MoneyStore.self) private var store
    let category: MoneyCategory
    let detail: String?
    @Binding var query: EntryQuery

    var body: some View {
        TickRow(title: category.name, detail: detail, isOn: query.includes(category)) { CategoryIcon(category: category) } action: {
            query.toggle(category, in: store.categories)
        }
    }
}

private struct TickRow<Icon: View>: View {
    let title: String
    let detail: String?
    let isOn: Bool
    @ViewBuilder let icon: Icon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
                    if let detail { Text(detail).textStyle(.label).foregroundStyle(Color.textSecondary) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isOn { Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.accentText).accessibilityHidden(true) }
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
