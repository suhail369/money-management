import Foundation

/// What the add screen edits. The store checks it and turns it into an entry.
public struct EntryDraft: Hashable, Sendable {
    public let id: UUID
    public var kind: EntryKind
    public var day: Day
    public var amount = Money.zero
    public var fee = Money.zero
    /// Set when it was paid in another currency. `amount` stays in rupees.
    public var original: ForeignAmount?
    public var accountID: UUID?
    public var toAccountID: UUID?
    public var categoryID: UUID?
    public var note = ""
    public var details = ""
    public var photoIDs: [UUID] = []
    /// Set when it is bought on EMI.
    public var emi: EMITerms?
    /// Set when it repeats.
    public var repeats: RepeatTerms?
    /// The user's answer for an entry dated the day a figure was confirmed: was it already in that figure?
    public var isInFromFigure = false
    public var isInToFigure = false

    public init(id: UUID = UUID(), kind: EntryKind, day: Day) {
        self.id = id
        self.kind = kind
        self.day = day
    }

    /// Everything but its day.
    public mutating func fill(from entry: EntryTemplate) {
        (kind, amount, fee) = (entry.kind, entry.amount, entry.fee)
        (accountID, toAccountID, categoryID) = (entry.accountID, entry.toAccountID, entry.categoryID)
        (note, details) = (entry.note, entry.details)
    }
}

extension EntryKind {
    /// Which categories fit. Moving money between accounts has none.
    public var categoryKind: CategoryKind? {
        switch self {
        case .expense, .refund: .expense
        case .income: .income
        case .transfer: nil
        }
    }
}

/// What an entry does to the balance of its account, or to its card's available limit.
public enum EntryOutcome: Hashable, Sendable {
    case becomes(Money)
    /// The confirmed figure already has this entry in it.
    case alreadyIn(Money)
    /// Dated in the future, so the figure stays as it is until then.
    case later(Money)
}

extension Ledger {
    /// Where the figure for this account is confirmed: on the account, or on the limit its card shares.
    public func target(for accountID: UUID) -> Checkpoint.Target {
        account(accountID)?.limitGroupID.map(Checkpoint.Target.limitGroup) ?? .account(accountID)
    }

    /// Nil when that side has no account, or the account was never confirmed.
    public func outcome(of entry: LedgerEntry, _ side: LedgerEntry.Side, on day: Day) -> EntryOutcome? {
        outcome(of: entry, side, in: adding(entry), on: day)
    }

    /// The same for something bought on EMI, which blocks its full price.
    public func outcome(of plan: EMIPlan, on day: Day) -> EntryOutcome? { outcome(of: plan.purchase, .from, in: adding(plan, on: day), on: day) }

    private func outcome(of entry: LedgerEntry, _ side: LedgerEntry.Side, in result: Ledger, on day: Day) -> EntryOutcome? {
        guard let accountID = side == .from ? entry.accountID : entry.toAccountID,
              let figure = result.figure(for: target(for: accountID), on: day) else { return nil }
        if entry.day > day { return .later(figure) }
        return isIncluded(entry, side) ? .alreadyIn(figure) : .becomes(figure)
    }

    /// Something bought on EMI, on the card used last for that, or else on the first one.
    public func emiDraft(on day: Day) -> EntryDraft {
        let cards = accounts.filter { $0.group == .creditCard && !$0.isHidden }
        let last = plans.filter { plan in cards.contains { $0.id == plan.cardID } }.max { $0.createdAt < $1.createdAt }
        var draft = EntryDraft(kind: .expense, day: day)
        (draft.accountID, draft.emi) = (last?.cardID ?? (cards.first { $0.owner == .mine } ?? cards.first)?.id, EMITerms())
        return draft
    }

    /// A new entry on the account used last for this kind, or else on the first one with money to spend.
    public func draft(_ kind: EntryKind, on day: Day) -> EntryDraft {
        let shown = accounts.filter { !$0.isHidden }
        let ids = Set(shown.map(\.id))
        let last = entries.filter { $0.kind == kind && !$0.isImported && !$0.addsItself && ids.contains($0.accountID) }.max { $0.createdAt < $1.createdAt }
        var draft = EntryDraft(kind: kind, day: day)
        draft.accountID = last?.accountID
            ?? (shown.first { $0.owner == .mine && $0.group.isSpendable } ?? shown.first { $0.owner == .mine } ?? shown.first)?.id
        return draft
    }

    public func draft(editing entry: LedgerEntry) -> EntryDraft {
        var draft = EntryDraft(id: entry.id, kind: entry.kind, day: entry.day)
        draft.fill(from: EntryTemplate(entry))
        (draft.original, draft.photoIDs) = (entry.original, entry.photoIDs)
        (draft.isInFromFigure, draft.isInToFigure) = (isIncluded(entry, .from), isIncluded(entry, .to))
        if entry.isEMIPurchase { draft.emi = plan(entry.id)?.terms }
        return draft
    }
}

/// One day of a list of entries.
public struct DayEntries: Identifiable, Hashable, Sendable {
    public let day: Day
    /// Newest first.
    public let entries: [LedgerEntry]
    /// Like the month's totals, without family accounts.
    public let spent: Money
    public let received: Money
    public var id: Day { day }

    /// Entries that are newest first, by day. Only those that count are added up.
    static func list(_ entries: [LedgerEntry], counts: (LedgerEntry) -> Bool) -> [DayEntries] {
        entries.chunked(by: \.day).map { day, entries in
            let counted = entries.filter(counts)
            return DayEntries(day: day, entries: entries, spent: counted.map(\.spent).sum(), received: counted.map(\.received).sum())
        }
    }
}

extension Ledger {
    /// Newest day first. Something bought on EMI is listed too, but adds nothing to what was spent.
    public func days(in month: Month) -> [DayEntries] {
        DayEntries.list(activity.filter { $0.day.inMonth == month }.newestFirst) { owner(of: $0) == .mine }
    }
}

extension LedgerEntry {
    /// What it adds to income.
    var received: Money { kind == .income ? amount : .zero }
}

extension [LedgerEntry] {
    var newestFirst: [LedgerEntry] { sorted { ($0.day, $0.createdAt) > ($1.day, $1.createdAt) } }
}

extension Array {
    /// Neighbours with the same key, together.
    func chunked<Key: Equatable>(by key: (Element) -> Key) -> [(Key, [Element])] {
        var result: [(Key, [Element])] = [], start = 0
        while start < count {
            let shared = key(self[start])
            let end = self[start...].firstIndex { key($0) != shared } ?? count
            result.append((shared, Array(self[start..<end])))
            start = end
        }
        return result
    }
}
