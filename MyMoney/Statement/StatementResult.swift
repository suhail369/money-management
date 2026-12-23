import MoneyCore
import MoneyStorage
import SwiftUI

/// What only the bank has, what only the app has, and what both have.
struct StatementResult: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let statement: Statement
    let account: Account
    @Binding var apart: Set<StatementMatch.Link>
    let onOtherFile: () -> Void
    let onColumns: () -> Void
    @State private var adding: Statement.Row?
    @State private var showsPairs = false

    var body: some View {
        let match = StatementMatch(statement, accountID: account.id, ledger: store.ledger, apart: apart)
        LazyVStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(period), \(counted(statement.rows.count, "row", "rows"))").textStyle(.body).foregroundStyle(Color.textSecondary)
                notices(match)
                // A card is confirmed by its limit, which a statement doesn't have.
                if !account.group.statementCountsDebt, let balance = statement.lastBalance { StatementBalance(account: account, balance: balance, day: statement.lastDay) }
            }
            .padding(.horizontal, EntriesView.margin)

            title("Not in the app", match.missing.count, match.missing.isEmpty ? "Everything on this statement is here." : "Tap one to add it.")
            ForEach(match.missingDays) { group in
                day(group.day)
                ForEach(group.rows) { row in MissingRow(row: row) { adding = row }.padding(.horizontal, EntriesView.margin) }
            }

            if !match.extra.isEmpty {
                title("Not on the statement", match.extra.count, "Not processed yet, or on the wrong account. Tap one to change it.")
                ForEach(match.extraDays) { group in
                    day(group.day)
                    ForEach(group.entries) { DayEntryRow(entry: $0).padding(.horizontal, EntriesView.margin) }
                }
            }

            if !match.pairs.isEmpty { pairs(match.pairs) }
            ButtonPair {
                Button("Another file", action: onOtherFile).buttonStyle(.pill(.secondary))
                Button("Change columns", action: onColumns).buttonStyle(.pill(.secondary))
            }
            .padding(.horizontal, EntriesView.margin).padding(.top, 28)
        }
        .padding(.vertical, 14)
        .sheet(item: $adding) { row in
            EntryForm(adding: row, then: rest(of: match.missing, after: row), accountID: account.id, in: store.ledger).appSheet()
        }
    }

    /// Those below it, and then those above.
    private func rest(of missing: [Statement.Row], after row: Statement.Row) -> [Statement.Row] {
        guard let index = missing.firstIndex(of: row) else { return [] }
        return Array(missing[(index + 1)...] + missing[..<index])
    }

    private var period: String {
        let first = statement.firstDay, last = statement.lastDay
        let end = last.date().formatted(.dateTime.day().month(.abbreviated).year())
        if first == last { return end }
        return "\(first.year == last.year ? first.shortDate : first.date().formatted(.dateTime.day().month(.abbreviated).year())) to \(end)"
    }

    // MARK: Parts

    @ViewBuilder private func notices(_ match: StatementMatch) -> some View {
        let problems = statement.problems
        if match.seemsWrong || statement.gaps > 0 || !problems.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if match.seemsWrong { Text("Hardly anything here fits \(account.name). Is this the right account?") }
                if statement.gaps > 0 { Text("The balance jumps \(statement.gaps == 1 ? "once" : "\(statement.gaps) times"), so some rows may be missing from this file.") }
                ForEach(problems.prefix(5), id: \.self) { Text("Row \($0.row.formatted(.number.grouping(.never))): \($0.reason).") }
                if problems.count > 5 { Text("And \(counted(problems.count - 5, "more row", "more rows")) like these.") }
            }
            .textStyle(.body).foregroundStyle(Color.warning)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    private func title(_ text: String, _ count: Int, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(text).textStyle(.title).foregroundStyle(Color.textPrimary)
                Spacer(minLength: 8)
                Text(count.formatted()).textStyle(.number).foregroundStyle(Color.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Text(detail).textStyle(.body).foregroundStyle(Color.textSecondary)
        }
        .padding(.horizontal, EntriesView.margin).padding(.top, 28).padding(.bottom, 6)
    }

    private func day(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                DayBadge(day: day)
                // Entries can be from just before or after the statement, so the month is always there.
                Text(day.date().formatted(.dateTime.month(.wide))).textStyle(.label).foregroundStyle(Color.textSecondary)
            }
            .padding(.horizontal, EntriesView.margin).padding(.vertical, 9)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(day.title(today: store.today))
                .accessibilityAddTraits(.isHeader)
            Color.cardBorder.frame(height: 1)
        }
    }

    @ViewBuilder private func pairs(_ pairs: [StatementMatch.Pair]) -> some View {
        Button { withAnimation(.snappy) { showsPairs.toggle() } } label: {
            HStack(spacing: 8) {
                Text("Already in the app").textStyle(.title).foregroundStyle(Color.textPrimary)
                Spacer(minLength: 8)
                Text(pairs.count.formatted()).textStyle(.number).foregroundStyle(Color.textSecondary)
                Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textSecondary).rotationEffect(.degrees(showsPairs ? 180 : 0))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Already in the app, \(pairs.count)")
        .accessibilityValue(showsPairs ? "Open" : "Closed")
        .accessibilityAddTraits(.isButton)
        .padding(.horizontal, EntriesView.margin).padding(.top, 18)
        if showsPairs {
            ForEach(pairs) { pair in
                PairRow(pair: pair) { apart.insert(pair.id) }.padding(.horizontal, EntriesView.margin)
            }
        }
    }
}

/// The balance at the end of the statement next to the app's own.
private struct StatementBalance: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let account: Account
    let balance: Money
    let day: Day

    var body: some View {
        let own = store.ledger.balance(of: account.id, on: store.today)
        VStack(alignment: .leading, spacing: 8) {
            DetailLine(title: "Statement, \(day.shortDate)", value: balance.formatted())
            if let own { DetailLine(title: "MyMoney, today", value: own.formatted()) }
            // The app always confirms today's balance, so an older one is only shown.
            if day.days(until: store.today) <= 1 {
                Button(own == balance ? "Confirm that it's right" : "Use the statement's balance") { router.sheet = .confirm(.account(account.id), shown: balance) }
                    .buttonStyle(.pill(.secondary)).padding(.top, 4)
            }
        }
        .card()
    }
}

/// A payment only the bank has.
private struct MissingRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let row: Statement.Row
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Text(row.text.isEmpty ? "No text" : row.text).textStyle(.row).foregroundStyle(Color.textPrimary).lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                EntryAmount(amount: row.amount.isNegative ? -row.amount : row.amount, kind: row.amount.isNegative ? .expense : .income).layoutPriority(1)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Adds it")
    }
}

/// The same payment on both sides. The bank's text is below the note.
private struct PairRow: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let pair: StatementMatch.Pair
    let onSplit: () -> Void

    var body: some View {
        let entry = pair.entry, amount = pair.row.amount
        Menu {
            Button("Open the entry", systemImage: "doc.text") { router.open(entry, in: store.ledger) }
            Button("Not the same", systemImage: "arrow.triangle.branch", action: onSplit)
        } label: {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text([entry.note, entry.details, entry.kind.title].first { !$0.isEmpty }!).textStyle(.row).foregroundStyle(Color.textPrimary)
                    if pair.row.text != entry.details { Text(pair.row.text).textStyle(.label).foregroundStyle(Color.textSecondary) }
                    Text(pair.days == 0 ? pair.row.day.shortDate : "\(entry.day.shortDate) here, \(pair.row.day.shortDate) at the bank")
                        .textStyle(.label).foregroundStyle(pair.days == 0 ? Color.textSecondary : .warning)
                }
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                EntryAmount(amount: amount.isNegative ? -amount : amount, kind: entry.kind == .transfer ? .transfer : amount.isNegative ? .expense : .income).layoutPriority(1)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }
}
