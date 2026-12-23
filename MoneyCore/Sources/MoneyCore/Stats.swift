import Foundation

/// Where money went, or where it came from. Follows the same rules as the month's totals.
public struct Stats: Sendable {
    /// What amounts are gathered under.
    public enum Topic: Hashable, Sendable {
        /// A main category stands for everything inside it.
        case category(UUID)
        case noCategory
        /// Fees paid for moving money between accounts.
        case fees
        /// Told apart by letters only, so capitals and accents make no difference. Empty for entries without a note.
        case note(String)
    }

    public struct Line: Identifiable, Hashable, Sendable {
        public let topic: Topic
        public let amount: Money
        /// Its part of everything above zero in the same list, from 0 to 1. Nil when more came back than was spent.
        public let share: Double?
        public var id: Topic { topic }

        /// The share as a whole percentage.
        public var percent: String? { share.map(\.asPercent) }
    }

    public struct NoteLine: Identifiable, Hashable, Sendable {
        /// As it is written most often. Empty for entries without a note.
        public let name: String
        public let topic: Topic
        /// How often it was bought or received. A refund lowers the amount, not this.
        public let count: Int
        public let amount: Money
        public var id: Topic { topic }
    }

    struct Part: Sendable {
        let entry: LedgerEntry
        let amount: Money
        /// Its main category, no category or fees.
        let main: Topic
        /// Nil when it is missing or was deleted.
        let categoryID: UUID?
        /// Not a refund or a fee.
        var isSpend: Bool { entry.kind == .expense }
    }

    public let kind: CategoryKind
    private let parts: [Part]
    private let ledger: Ledger
    /// The user's own order, for categories with the same amount.
    private let order: [Topic: Int]

    private init(kind: CategoryKind, parts: [Part], ledger: Ledger, order: [Topic: Int]) {
        (self.kind, self.parts, self.ledger, self.order) = (kind, parts, ledger, order)
    }

    public init(ledger: Ledger, categories: CategoryTree, kind: CategoryKind) {
        self.ledger = ledger
        self.kind = kind
        order = Dictionary(categories.all.enumerated().map { (.category($0.element.id), $0.offset) }, uniquingKeysWith: { a, _ in a })
        parts = ledger.entries.compactMap { entry in
            let amount = switch kind {
            case .expense: entry.spent
            case .income: entry.kind == .income ? entry.amount : .zero
            }
            guard amount != .zero, ledger.owner(of: entry) == .mine else { return nil }
            if entry.kind == .transfer { return Part(entry: entry, amount: amount, main: .fees, categoryID: nil) }
            let category = entry.categoryID.flatMap { categories[$0] }
            let main = category.map { $0.parentID.flatMap { categories[$0] } ?? $0 }
            return Part(entry: entry, amount: amount, main: main.map { .category($0.id) } ?? .noCategory, categoryID: category?.id)
        }
    }

    /// Of the first entry that counts here.
    var firstDay: Day? { parts.map(\.entry.day).min() }

    /// Without everything else. Quicker for a page about one topic.
    public func only(_ topic: Topic) -> Stats {
        let keys = NoteKeys()
        return Stats(kind: kind, parts: parts.filter { belongs($0, to: topic, keys) }, ledger: ledger, order: order)
    }

    /// Everything in the period, or only what belongs to one topic.
    public func total(in period: Period, of topic: Topic? = nil) -> Money { parts(in: period, of: topic).map(\.amount).sum() }

    /// Main categories, biggest first. They add up to the total.
    public func lines(in period: Period) -> [Line] { lines(parts(in: period), by: \.main) }

    /// What is inside a main category. Its own ID stands for what has no sub-category. Empty when nothing has one.
    public func subcategories(of id: UUID, in period: Period) -> [Line] {
        let inside = lines(parts(in: period, of: .category(id))) { $0.categoryID.map { .category($0) } ?? .noCategory }
        return inside.contains { $0.topic != .category(id) } ? inside : []
    }

    /// The same amounts by note: biggest first, or the most frequent.
    public func notes(in period: Period, mostOftenFirst: Bool = false) -> [NoteLine] {
        let keys = NoteKeys()
        return Dictionary(grouping: parts(in: period)) { keys[$0.entry.note] }.compactMap { key, parts -> NoteLine? in
            let amount = parts.map(\.amount).sum()
            guard amount != .zero else { return nil }
            return NoteLine(name: parts.map(\.entry).usualNote, topic: .note(key), count: parts.count { $0.entry.kind != .refund }, amount: amount)
        }
        .sorted { a, b in
            if mostOftenFirst, a.count != b.count { return a.count > b.count }
            return a.amount == b.amount ? a.name < b.name : a.amount > b.amount
        }
    }

    /// How much of the total was paid from banks and cash, and how much on cards.
    public func paidFrom(in period: Period) -> (accounts: Money, cards: Money) {
        let parts = parts(in: period), cards = parts.filter { ledger.account($0.entry.accountID)?.group == .creditCard }.map(\.amount).sum()
        return (parts.map(\.amount).sum() - cards, cards)
    }

    /// Newest first.
    public func entries(in period: Period, of topic: Topic) -> [LedgerEntry] {
        parts(in: period, of: topic).map(\.entry).newestFirst
    }

    func parts(in period: Period, of topic: Topic? = nil) -> [Part] {
        let first = period.firstDay, last = period.lastDay, keys = NoteKeys()
        return parts.filter { first <= $0.entry.day && $0.entry.day <= last && belongs($0, to: topic, keys) }
    }

    private func belongs(_ part: Part, to topic: Topic?, _ keys: NoteKeys) -> Bool {
        switch topic {
        case nil: true
        case .category(let id): part.main == topic || part.categoryID == id
        case .noCategory, .fees: part.main == topic
        case .note(let key): keys[part.entry.note] == key
        }
    }

    /// Remembers what it worked out, because the same few notes come back in thousands of entries.
    private final class NoteKeys {
        private var known: [String: String] = [:]

        subscript(note: String) -> String {
            if let key = known[note] { return key }
            let key = NoteIndex.key(note)
            known[note] = key
            return key
        }
    }

    private func lines(_ parts: [Part], by topic: (Part) -> Topic) -> [Line] {
        let amounts = Dictionary(grouping: parts, by: topic).mapValues { $0.map(\.amount).sum() }.filter { $0.value != .zero }
        let whole = Double(amounts.values.filter { $0 > .zero }.sum().paise)
        return amounts.map { Line(topic: $0.key, amount: $0.value, share: $0.value > .zero ? Double($0.value.paise) / whole : nil) }
            .sorted { a, b in a.amount == b.amount ? place(a.topic) < place(b.topic) : a.amount > b.amount }
    }

    /// Where it stands when amounts are the same.
    func place(_ topic: Topic) -> Int { order[topic] ?? (topic == .fees ? .max : .max - 1) }
}

extension [LedgerEntry] {
    /// As it is written most often.
    var usualNote: String {
        var spellings: [String: Int] = [:]
        for (note, entries) in Dictionary(grouping: self, by: \.note) { spellings[NoteIndex.clean(note), default: 0] += entries.count }
        return spellings.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? ""
    }
}

/// One month of a year's list.
public struct MonthLine: Identifiable, Hashable, Sendable {
    public struct Week: Identifiable, Hashable, Sendable {
        public let days: ClosedRange<Day>
        public let received: Money
        public let spent: Money
        public var id: Day { days.lowerBound }
    }

    public let month: Month
    public let received: Money
    public let spent: Money
    /// Newest first.
    public let weeks: [Week]
    public var id: Month { month }
}

extension Ledger {
    /// From the first entry to the last, and always today.
    public func activityDays(today: Day) -> ClosedRange<Day> {
        let days = activity.map(\.day)
        return min(days.min() ?? today, today)...max(days.max() ?? today, today)
    }

    /// Newest month first, without family accounts. Months before the first entry and after today are left out.
    public func months(in year: Int, today: Day) -> [MonthLine] {
        let range = activityDays(today: today)
        var days: [Day: (received: Money, spent: Money)] = [:]
        for entry in entries where entry.day.year == year && owner(of: entry) == .mine {
            days[entry.day, default: (.zero, .zero)].spent += entry.spent
            if entry.kind == .income { days[entry.day, default: (.zero, .zero)].received += entry.amount }
        }
        return (1...12).reversed().map { Month(year, $0) }
            .filter { range.lowerBound.inMonth <= $0 && $0 <= range.upperBound.inMonth }
            .map { month in
                let weeks = month.weeks.reversed().map { week in
                    let found = days.filter { week.contains($0.key) }.values
                    return MonthLine.Week(days: week, received: found.map(\.received).sum(), spent: found.map(\.spent).sum())
                }
                return MonthLine(month: month, received: weeks.map(\.received).sum(), spent: weeks.map(\.spent).sum(), weeks: weeks)
            }
    }
}
