import MoneyCore
import MoneyStorage
import SwiftUI

/// Finds entries of any date by what is written on them, their amount, and filters.
struct SearchView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @State private var query: EntryQuery
    @State private var search = EntrySearch(ledger: Ledger(accounts: []), categories: CategoryTree())
    @State private var biggestFirst = false
    @State private var picks: FilterList?
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var hasOpened = false
    @FocusState private var isTyping: Bool

    /// Begins with these accounts chosen.
    init(accountIDs: Set<UUID>) { _query = State(initialValue: EntryQuery(accountIDs: accountIDs)) }

    var body: some View {
        let results = search.results(for: query)
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                field
                FilterChips(query: $query, picks: $picks)
                if case .dates(let first, let last) = query.period { DatesPicker(first: first, last: last) { query.period = $0 } }
            }
            .padding(.horizontal, EntriesView.margin)
            .padding(.top, 6)
            .padding(.bottom, 10)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    if query.isEmpty {
                        message("Descriptions, categories and accounts are searched too. With more than one word, all of them must fit.")
                    } else if results.entries.isEmpty {
                        message("Nothing found")
                        if query.hasFilters { Button("Clear filters") { query.clearFilters() }.buttonStyle(.pill(.secondary)).fixedSize().frame(maxWidth: .infinity).padding(.top, 16) }
                    } else {
                        SearchSummary(results: results, biggestFirst: $biggestFirst).padding(.horizontal, EntriesView.margin).padding(.bottom, 12)
                        list(results)
                    }
                }
                .padding(.bottom, 14)
            }
            .scrollPosition($scroll)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
        .environment(\.typedSearch, query)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $picks) { list in FilterSheet(list: list, query: $query, count: results.entries.count).appSheet() }
        .onChange(of: store.changes, initial: true) { search = EntrySearch(ledger: store.ledger, categories: store.categories) }
        .onChange(of: query) { old, new in
            scroll.scrollTo(edge: .top)
            // A filter was chosen, so make room for the result.
            if old.text == new.text { isTyping = false }
        }
        .onChange(of: picks) { isTyping = false }
        .onChange(of: router.opened) { isTyping = false }
        .onAppear {
            // Not again when coming back from an entry's page.
            if !hasOpened { (hasOpened, isTyping) = (true, true) }
        }
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.textSecondary).accessibilityHidden(true)
            TextField("Search", text: $query.text, prompt: Text("Note or amount").foregroundStyle(Color.textSecondary))
                .foregroundStyle(Color.textPrimary)
                .focused($isTyping)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !query.text.isEmpty {
                Button { query.text = ""; isTyping = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textSecondary).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear the text")
                .padding(.trailing, -12)
            }
        }
        .textStyle(.body)
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .background(Color.track, in: Capsule())
    }

    private func message(_ text: String) -> some View {
        Text(text).textStyle(.body).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.horizontal, Metrics.margin).padding(.top, 40)
    }

    @ViewBuilder private func list(_ results: EntryResults) -> some View {
        if biggestFirst {
            ForEach(results.biggestFirst) { EntryLine(entry: $0, showsDay: true).padding(.horizontal, EntriesView.margin) }
        } else {
            ForEach(results.months) { group in
                Section {
                    ForEach(group.days) { day in
                        if day.id != group.days.first?.id { Color.track.frame(height: 8) }
                        DaySection(group: day)
                    }
                } header: {
                    MonthHeading(group: group)
                }
            }
        }
    }
}

/// How many there are and what they add up to.
private struct SearchSummary: View {
    let results: EntryResults
    @Binding var biggestFirst: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                HStack { count; Spacer(minLength: 8); sorting }
                VStack(alignment: .leading, spacing: 0) { count; sorting }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) { totals.fixedSize() }
                VStack(alignment: .leading, spacing: 4) { totals }
            }
            if results.leavesOutFamily { Text("Family accounts aren't in these totals.").textStyle(.label).foregroundStyle(Color.textSecondary).padding(.top, 4) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var count: some View { Text(results.entries.count.entries).textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader) }

    /// Only what there is, so a search for one thing doesn't show zeros.
    @ViewBuilder private var totals: some View {
        if results.spent > .zero { total("Spent", results.spent) }
        if results.spent.isNegative { total("Refunded", -results.spent, .income) }
        if results.received > .zero { total("Income", results.received, .income) }
        if results.moved > .zero { total("Moved", results.moved) }
    }

    private func total(_ title: String, _ amount: Money, _ color: Color = .textPrimary) -> some View {
        Text("\(title) \(Text(amount.formatted()).foregroundStyle(color).fontWeight(.semibold))").textStyle(.body).foregroundStyle(Color.textSecondary)
    }

    private var sorting: some View {
        Menu {
            Picker("Order", selection: $biggestFirst) {
                Text("Newest first").tag(false)
                Text("Biggest first").tag(true)
            }
        } label: {
            Label(biggestFirst ? "Biggest" : "Newest", systemImage: "arrow.up.arrow.down").textStyle(.label).fontWeight(.medium)
                .foregroundStyle(Color.accentText).frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(biggestFirst ? "Biggest first" : "Newest first")
    }
}

/// Stays on top while its entries scroll by.
private struct MonthHeading: View {
    let group: EntryResults.MonthGroup

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { title.fixedSize(); Spacer(minLength: 0); amounts }
            VStack(alignment: .leading, spacing: 4) { title; HStack(spacing: 18) { amounts } }
            VStack(alignment: .leading, spacing: 4) { title; amounts }
        }
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .padding(.horizontal, EntriesView.margin)
        .padding(.vertical, 8)
        .background(Color.track)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(group.month.title), income \(group.received.formatted()), spent \(group.spent.formatted())")
        .accessibilityAddTraits(.isHeader)
    }

    private var title: some View { Text(group.month.title).textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.textPrimary) }

    @ViewBuilder private var amounts: some View {
        if group.received > .zero { Text(group.received.formatted()).textStyle(.row).foregroundStyle(Color.income).fixedSize() }
        Text(group.spent.formatted()).textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.textPrimary).fixedSize()
    }
}

extension Int {
    /// Such as `1 entry` or `12 entries`.
    var entries: String { self == 1 ? "1 entry" : "\(formatted()) entries" }
}

extension EnvironmentValues {
    /// What the user is searching for, so the rows of the result can mark it.
    @Entry var typedSearch = EntryQuery()
}
