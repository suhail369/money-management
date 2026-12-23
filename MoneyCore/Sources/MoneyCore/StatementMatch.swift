import Foundation

/// Which payments on a statement are in the app already, and what only one of the two has.
///
/// Compares the amount, the direction and the day. Banks write names their own way, so those say nothing.
public struct StatementMatch: Sendable {
    /// A row and an entry that aren't the same payment, because the user said so.
    public struct Link: Hashable, Sendable {
        public let rowID: Int
        public let entryID: UUID

        public init(rowID: Int, entryID: UUID) {
            self.rowID = rowID
            self.entryID = entryID
        }
    }

    public struct Pair: Identifiable, Hashable, Sendable {
        public let row: Statement.Row
        public let entry: LedgerEntry
        /// How many days later the bank has it.
        public var days: Int { entry.day.days(until: row.day) }
        public var id: Link { Link(rowID: row.id, entryID: entry.id) }
    }

    /// On the statement only, newest first.
    public let missing: [Statement.Row]
    /// In the app only, newest first, and only from the days of the statement.
    public let extra: [LedgerEntry]
    /// Those on different days come first, then the newest.
    public let pairs: [Pair]
    /// Hardly anything fits, so this may be the statement of another account.
    public let seemsWrong: Bool

    public struct RowDay: Identifiable, Hashable, Sendable {
        public let day: Day
        public let rows: [Statement.Row]
        /// Not the day: a list of entries on the same page has groups with that ID.
        public var id: Int { rows[0].id }
    }

    public var missingDays: [RowDay] { missing.chunked(by: \.day).map(RowDay.init) }
    public var extraDays: [DayEntries] { DayEntries.list(extra) { _ in true } }

    /// Cards and transfers often arrive a few days late.
    private static let mostDays = 7
    /// For entries before or after the statement, where the real row may be on another one.
    private static let mostDaysOutside = 3

    private struct Item {
        let entry: LedgerEntry
        /// Below zero for money out, like on the statement.
        var amount: Money
        /// From the days of the statement.
        let isInside: Bool
    }

    public init(_ statement: Statement, accountID: UUID, ledger: Ledger, apart: Set<Link> = []) {
        let period = statement.firstDay...statement.lastDay
        let near = period.lowerBound.adding(days: -Self.mostDaysOutside)...period.upperBound.adding(days: Self.mostDaysOutside)
        let items = ledger.activity.filter { near.contains($0.day) }.flatMap { entry in
            [LedgerEntry.Side.from, .to].compactMap { side -> Item? in
                guard (side == .from ? entry.accountID : entry.toAccountID) == accountID else { return nil }
                return Item(entry: entry, amount: entry.isEMIPurchase ? -entry.amount : Ledger.moneyIn(entry, side), isInside: period.contains(entry.day))
            }
        }
        // Some banks charge the fee of a transfer on its own.
        let withoutFee = items.filter { $0.entry.fee > .zero && $0.amount.isNegative }.map { item in
            var item = item
            item.amount = -item.entry.amount
            return item
        }

        var pairs: [Pair] = []
        /// Pairs what is still free.
        func pair(_ items: [Item], apart: Set<Link>) {
            let usedRows = Set(pairs.map(\.row.id)), usedEntries = Set(pairs.map(\.entry.id))
            let rows = Dictionary(grouping: statement.rows.filter { !usedRows.contains($0.id) }, by: \.amount)
            for (amount, items) in Dictionary(grouping: items.filter { !usedEntries.contains($0.entry.id) }, by: \.amount) {
                pairs += Self.pairs(rows[amount] ?? [], items, apart: apart).map { Pair(row: $0, entry: $1.entry) }
            }
        }
        func pairAll(apart: Set<Link>) {
            pair(items, apart: apart)
            let whole = Set(pairs.map(\.entry.id))
            pair(withoutFee, apart: apart)
            for sent in pairs where sent.entry.fee > .zero && !whole.contains(sent.entry.id) {
                let used = Set(pairs.map(\.row.id))
                let fees = statement.rows.filter { $0.amount == -sent.entry.fee && !used.contains($0.id) && !apart.contains(Link(rowID: $0.id, entryID: sent.entry.id)) }
                guard let fee = fees.min(by: { abs(sent.row.day.days(until: $0.day)) < abs(sent.row.day.days(until: $1.day)) }),
                      abs(sent.row.day.days(until: fee.day)) <= Self.mostDays else { continue }
                pairs.append(Pair(row: fee, entry: sent.entry))
            }
        }
        pairAll(apart: [])
        // Only what the user split looks for something else. All other pairs stay as they are.
        let split = pairs.filter { apart.contains($0.id) }
        if !split.isEmpty {
            // A fee says nothing without its transfer.
            let freed = Set(split.filter { $0.row.amount != -$0.entry.fee }.map(\.entry.id))
            pairs.removeAll { apart.contains($0.id) || freed.contains($0.entry.id) }
            pairAll(apart: apart)
        }

        let usedRows = Set(pairs.map(\.row.id)), usedEntries = Set(pairs.map(\.entry.id)), inside = items.filter(\.isInside)
        missing = statement.rows.filter { !usedRows.contains($0.id) }.reversed()
        extra = inside.map(\.entry).filter { !usedEntries.contains($0.id) }.newestFirst
        self.pairs = pairs.sorted { a, b in
            if (a.days == 0) != (b.days == 0) { return a.days != 0 }
            return (a.row.day, a.row.id) > (b.row.day, b.row.id)
        }
        let fewer = min(statement.rows.count, inside.count)
        seemsWrong = fewer >= 5 && usedRows.count * 5 < fewer
    }

    /// The best pairs of rows and entries with the same amount: as many as possible and as close as possible.
    /// A day costs more the further apart they are already, because one forgotten payment is more likely than several that are all a week late.
    private static func pairs(_ rows: [Statement.Row], _ items: [Item], apart: Set<Link>) -> [(Statement.Row, Item)] {
        if rows.isEmpty || items.isEmpty { return [] }
        let rows = rows.sorted { ($0.day, $0.id) < ($1.day, $1.id) }
        let items = items.sorted { ($0.entry.day, $0.entry.createdAt, $0.entry.id.uuidString) < ($1.entry.day, $1.entry.createdAt, $1.entry.id.uuidString) }
        let start = min(rows[0].day, items[0].entry.day)
        let rowDays = rows.map { start.days(until: $0.day) }, itemDays = items.map { start.days(until: $0.entry.day) }

        // The best result from every row and entry on.
        let width = items.count + 1
        var best = [Int32](repeating: 0, count: (rows.count + 1) * width)
        func worth(_ r: Int, _ i: Int) -> Int32? {
            let distance = abs(rowDays[r] - itemDays[i]), isInside = items[i].isInside
            guard distance <= (isInside ? mostDays : mostDaysOutside), apart.isEmpty || !apart.contains(Link(rowID: rows[r].id, entryID: items[i].entry.id)) else { return nil }
            // Two that are both a week late are worth less than one on the right day. One from other days comes after every one from the statement's own.
            let week = mostDays * mostDays, worth = 2 * week - 1 - distance * distance - (isInside ? 0 : week)
            return Int32(worth) + best[(r + 1) * width + i + 1]
        }
        for r in rows.indices.reversed() {
            for i in items.indices.reversed() { best[r * width + i] = max(best[(r + 1) * width + i], best[r * width + i + 1], worth(r, i) ?? 0) }
        }
        var found: [(Statement.Row, Item)] = [], r = 0, i = 0
        while r < rows.count, i < items.count {
            if let worth = worth(r, i), worth == best[r * width + i] {
                found.append((rows[r], items[i]))
                (r, i) = (r + 1, i + 1)
            } else if best[(r + 1) * width + i] == best[r * width + i] {
                r += 1
            } else {
                i += 1
            }
        }
        return found
    }
}

// MARK: - Adding a row

extension AccountGroup {
    /// A card's or loan's statement counts what is owed, so its balance and plain amounts mean the opposite of a bank account's.
    public var statementCountsDebt: Bool { self == .creditCard || self == .loan }
}

extension Statement.Row {
    /// What it can be. Money that went out can't be income.
    public var kinds: [EntryKind] { amount.isNegative ? [.expense, .transfer] : [.income, .refund, .transfer] }
}

extension Ledger {
    /// What a row most likely is. Money that comes in on a card or loan usually pays it off.
    public func kind(of row: Statement.Row, accountID: UUID) -> EntryKind {
        row.amount.isNegative ? .expense : account(accountID)?.group.statementCountsDebt == true ? .transfer : .income
    }

    /// A new entry with what the statement knows. The bank's text isn't a note, because then it would be suggested later.
    public func draft(_ row: Statement.Row, as kind: EntryKind, accountID: UUID) -> EntryDraft {
        var draft = EntryDraft(kind: kind, day: row.day)
        (draft.amount, draft.details) = (row.amount.isNegative ? -row.amount : row.amount, row.text)
        if kind == .transfer, !row.amount.isNegative { draft.toAccountID = accountID } else { draft.accountID = accountID }
        return draft
    }
}
