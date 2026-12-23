import Foundation

/// Something the user starred, to add it again. A copy, so changing the entry it came from doesn't change it.
public struct Star: Identifiable, Hashable, Sendable {
    public var id: UUID
    /// The order they are shown in.
    public var addedAt: Date
    public var entry: EntryTemplate

    public init(id: UUID = UUID(), addedAt: Date, entry: EntryTemplate) {
        self.id = id
        self.addedAt = addedAt
        self.entry = entry
    }
}

/// What can be added again: what the user starred, and what they add often. Ready to be searched while typing.
public struct QuickAdd: Sendable {
    private static let days = 90, mostOften = 8, mostFound = 30

    /// What makes two entries the same thing to add.
    private struct Key: Hashable {
        let kind: EntryKind, note: String, categoryID: UUID?, accountID: UUID, toAccountID: UUID?

        init(_ entry: EntryTemplate) {
            (kind, note, categoryID) = (entry.kind, NoteIndex.key(entry.note), entry.categoryID)
            (accountID, toAccountID) = (entry.accountID, entry.toAccountID)
        }
    }

    private struct Line<Item: Sendable>: Sendable {
        let item: Item
        let text: [UInt8]
        /// Nil when it is left empty.
        let amount: Money?
    }

    private let stars: [Line<Star>]
    /// The most used first.
    private let used: [Line<EntryTemplate>]
    private let often: [EntryTemplate]

    public init(ledger: Ledger, categories: CategoryTree, stars: [Star], today: Day) {
        let shown = Set(ledger.accounts.filter { !$0.isHidden }.map(\.id))
        let canBeAdded = { (entry: EntryTemplate) in shown.contains(entry.accountID) && (entry.toAccountID.map(shown.contains) ?? true) }
        self.stars = stars.filter { canBeAdded($0.entry) }.map { Line(item: $0, text: EntrySearch.letters(of: $0.entry, ledger, categories), amount: $0.entry.amount) }

        let listed = Set(stars.map { Key($0.entry) } + ledger.repeats.map { Key($0.entry) })
        var uses: [Key: (entry: EntryTemplate, last: Date, day: Day, count: Int, score: Double)] = [:]
        for entry in ledger.entries where entry.emi == nil && !entry.addsItself {
            let ago = entry.day.days(until: today)
            guard ago < Self.days else { continue }
            var template = EntryTemplate(entry)
            (template.amount, template.fee, template.note, template.details) = (.zero, .zero, NoteIndex.clean(entry.note), "")
            guard !template.note.isEmpty || template.categoryID != nil || template.kind == .transfer, canBeAdded(template) else { continue }
            let key = Key(template)
            guard !listed.contains(key) else { continue }
            // Half as much for every two weeks that passed.
            let score = pow(0.5, Double(max(ago, 0)) / 14)
            if let use = uses[key] {
                let isNewer = (entry.day, entry.createdAt) > (use.day, use.last)
                uses[key] = (isNewer ? template : use.entry, isNewer ? entry.createdAt : use.last, max(use.day, entry.day), use.count + 1, use.score + score)
            } else {
                uses[key] = (template, entry.createdAt, entry.day, 1, score)
            }
        }
        let sorted = uses.values.sorted { ($0.score, $0.day, $0.last, $1.entry.note) > ($1.score, $1.day, $1.last, $0.entry.note) }
        used = sorted.map { Line(item: $0.entry, text: EntrySearch.letters(of: $0.entry, ledger, categories), amount: nil) }
        often = sorted.filter { $0.count > 1 }.prefix(Self.mostOften).map(\.entry)
    }

    /// Everything that fits what was typed, or the starred and the often used ones when nothing was.
    public func results(for text: String) -> (stars: [Star], entries: [EntryTemplate]) {
        let words = EntrySearch.words(EntryQuery(text: text))
        guard !words.isEmpty else { return (stars.map(\.item), often) }
        return (stars.filter { EntrySearch.has(words, $0.text, $0.amount) }.map(\.item),
                Array(used.lazy.filter { EntrySearch.has(words, $0.text, $0.amount) }.prefix(Self.mostFound).map(\.item)))
    }
}

extension Ledger {
    /// A new entry like this one. A hidden or deleted account or category is left empty, so the user chooses another.
    public func draft(_ entry: EntryTemplate, on day: Day, categories: CategoryTree) -> EntryDraft {
        var draft = EntryDraft(kind: entry.kind, day: day)
        draft.fill(from: entry)
        let shown = { (id: UUID) in accounts.contains { $0.id == id && !$0.isHidden } }
        draft.accountID = draft.accountID.flatMap { shown($0) ? $0 : nil }
        draft.toAccountID = draft.toAccountID.flatMap { shown($0) ? $0 : nil }
        draft.categoryID = draft.categoryID.flatMap { categories[$0]?.id }
        return draft
    }
}
