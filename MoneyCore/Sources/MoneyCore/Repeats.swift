import Foundation

/// How often an entry comes back.
public enum Frequency: String, Codable, CaseIterable, Sendable {
    case daily, weekdays, weekends, weekly, twoWeekly, fourWeekly, monthly, monthEnd, twoMonthly, threeMonthly, fourMonthly, sixMonthly, yearly

    public var title: String {
        switch self {
        case .daily: "Every day"
        case .weekdays: "Monday to Friday"
        case .weekends: "Saturday and Sunday"
        case .weekly: "Every week"
        case .twoWeekly: "Every 2 weeks"
        case .fourWeekly: "Every 4 weeks"
        case .monthly: "Every month"
        case .monthEnd: "Last day of the month"
        case .twoMonthly: "Every 2 months"
        case .threeMonthly: "Every 3 months"
        case .fourMonthly: "Every 4 months"
        case .sixMonthly: "Every 6 months"
        case .yearly: "Every year"
        }
    }

    private enum Step { case days(Int), months(Int), weekdays(ClosedRange<Int>), monthEnd }

    private var step: Step {
        switch self {
        case .daily: .days(1)
        case .weekdays: .weekdays(1...5)
        case .weekends: .weekdays(6...7)
        case .weekly: .days(7)
        case .twoWeekly: .days(14)
        case .fourWeekly: .days(28)
        case .monthly: .months(1)
        case .monthEnd: .monthEnd
        case .twoMonthly: .months(2)
        case .threeMonthly: .months(3)
        case .fourMonthly: .months(4)
        case .sixMonthly: .months(6)
        case .yearly: .months(12)
        }
    }

    /// The first day after `day` that it falls on, counted from `start`, which is the earliest one.
    /// Always counted from the start, so a short month doesn't move the ones after it.
    func first(from start: Day, after day: Day) -> Day {
        let earliest = max(start, day.adding(days: 1))
        switch step {
        case .days(let count):
            return start.adding(days: (start.days(until: earliest) + count - 1) / count * count)
        case .months(let count):
            var steps = ((earliest.year - start.year) * 12 + earliest.month - start.month) / count
            while start.adding(months: steps * count) < earliest { steps += 1 }
            return start.adding(months: steps * count)
        case .weekdays(let range):
            var day = earliest
            while !range.contains(day.weekday) { day = day.adding(days: 1) }
            return day
        case .monthEnd: return earliest.inMonth.lastDay
        }
    }
}

extension Frequency {
    /// Every day it falls on after `day`, up to and with `last`.
    func days(from start: Day, after day: Day, through last: Day) -> [Day] {
        var days: [Day] = [], next = first(from: start, after: day)
        while next <= last {
            days.append(next)
            next = first(from: start, after: next)
        }
        return days
    }
}

/// What an entry says, without its day. For adding the same again.
public struct EntryTemplate: Hashable, Sendable {
    public var kind: EntryKind
    public var amount: Money
    public var fee: Money
    public var accountID: UUID
    public var toAccountID: UUID?
    public var categoryID: UUID?
    public var note: String
    public var details: String

    public init(kind: EntryKind, amount: Money, fee: Money = .zero, accountID: UUID, toAccountID: UUID? = nil, categoryID: UUID? = nil, note: String = "",
                details: String = "") {
        self.kind = kind
        self.amount = amount
        self.fee = fee
        self.accountID = accountID
        self.toAccountID = toAccountID
        self.categoryID = categoryID
        self.note = note
        self.details = details
    }

    public init(_ entry: LedgerEntry) {
        self.init(kind: entry.kind, amount: entry.amount, fee: entry.fee, accountID: entry.accountID, toAccountID: entry.toAccountID, categoryID: entry.categoryID,
                  note: entry.note, details: entry.details)
    }

    public func uses(_ accountID: UUID) -> Bool { self.accountID == accountID || toAccountID == accountID }
}

/// How an entry repeats, as chosen on the add screen.
public struct RepeatTerms: Hashable, Sendable {
    public var frequency: Frequency
    /// Nil counts from the entry's own day.
    public var next: Day?
    /// Nothing comes after this day. Nil goes on.
    public var last: Day?

    public init(_ frequency: Frequency = .monthly, next: Day? = nil, last: Day? = nil) {
        self.frequency = frequency
        self.next = next
        self.last = last
    }

    /// The day of the first one that adds itself, for an entry of `day`.
    public func first(after day: Day, today: Day) -> Day { frequency.first(from: next ?? day, after: done(after: day, today: today)) }

    /// How many add themselves until the last day, for an entry of `day`. Nil when there is none.
    public func left(after day: Day, today: Day) -> Int? { last.map { frequency.days(from: next ?? day, after: done(after: day, today: today), through: $0).count } }

    /// Always at least today, because earlier ones may already be there.
    fileprivate func done(after day: Day, today: Day) -> Day { max(next?.adding(days: -1) ?? day, today) }
}

/// An entry that is added again by itself. It has the ID of the entry it began with.
public struct RepeatRule: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var entry: EntryTemplate
    public var frequency: Frequency
    /// The day it counts from.
    public var start: Day
    /// Every day up to here is dealt with. That is why one that was deleted doesn't come back.
    public var doneThrough: Day
    /// Set when it is a subscription, which can change its price.
    public var subscription: Subscription?
    /// Nothing comes after this day. Nil while it goes on, like subscriptions and the EMI of a loan do.
    public var last: Day?

    public init(id: UUID, createdAt: Date, entry: EntryTemplate, frequency: Frequency, start: Day, doneThrough: Day, subscription: Subscription? = nil, last: Day? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.entry = entry
        self.frequency = frequency
        self.start = start
        self.doneThrough = doneThrough
        self.subscription = subscription
        self.last = last
    }

    /// `entry` is the first one. The next is always after `today`.
    public init(repeating entry: LedgerEntry, _ terms: RepeatTerms, today: Day) {
        self.init(id: entry.id, createdAt: entry.createdAt, entry: EntryTemplate(entry), frequency: terms.frequency, start: terms.next ?? entry.day,
                  doneThrough: terms.done(after: entry.day, today: today), last: terms.last)
    }

    /// The day of the next one.
    public var next: Day { frequency.first(from: start, after: doneThrough) }

    /// Its last one is there already.
    public var hasEnded: Bool { last.map { next > $0 } ?? false }

    /// How many are still to come until its last day. Nil when it has none.
    public var left: Int? { last.map { days(after: doneThrough, through: $0).count } }

    /// The next day stays the same until the user picks another one.
    public func changed(to entry: EntryTemplate, _ terms: RepeatTerms, today: Day) -> RepeatRule {
        var new = self
        (new.entry, new.frequency, new.last) = (entry, terms.frequency, terms.last)
        let next = terms.next ?? next
        if new.next != next { (new.start, new.doneThrough) = (next, max(next.adding(days: -1), today)) }
        return new
    }

    /// Its days still to come after `day`.
    public func days(after day: Day, through end: Day) -> [Day] {
        frequency.days(from: start, after: max(day, doneThrough), through: last.map { min($0, end) } ?? end)
    }

    /// The entries it adds up to `last`. IDs are fixed for each day, so adding twice can't make a double.
    /// They count as added at midnight, before anything the user did that day. A day that costs nothing adds nothing.
    public func entries(through last: Day) -> [LedgerEntry] {
        days(after: doneThrough, through: last).filter { amount(on: $0) > .zero }.map { day in
            LedgerEntry(id: UUID(hashing: "\(id.uuidString)@\(day.isoText)"), kind: entry.kind, day: day, createdAt: day.date().addingTimeInterval(-12 * 3600),
                        amount: amount(on: day), fee: entry.fee, accountID: entry.accountID, toAccountID: entry.toAccountID, categoryID: entry.categoryID,
                        note: entry.note, details: entry.details, repeatID: id)
        }
    }
}

extension LedgerEntry {
    /// Money paid to a loan. It is spent, and less is owed.
    public var paysLoan: Bool { kind == .expense && toAccountID != nil }

    /// Added on its day without the user, like an instalment or a repeating entry.
    var addsItself: Bool { isInstalment || repeatID != nil }
}

/// What repeating entries still add this month.
public struct StillToCome: Hashable, Sendable {
    public var count = 0
    /// Without family accounts, like every total.
    public var spent = Money.zero
    public var received = Money.zero
}

extension Ledger {
    /// The repeat an entry began or was added by, while it still runs.
    public func repeatRule(for entry: LedgerEntry) -> RepeatRule? { repeats.first { $0.id == entry.repeatID } ?? repeats.first { $0.id == entry.id } }

    /// Added by a repeat, or the one that began it.
    public func isRepeating(_ entry: LedgerEntry) -> Bool { entry.repeatID != nil || repeats.contains { $0.id == entry.id } }

    /// One on a hidden account adds nothing.
    public func isPaused(_ rule: RepeatRule) -> Bool { accounts.contains { $0.isHidden && rule.entry.uses($0.id) } }

    /// What repeating entries add by `day`, and the repeats as they are after that.
    public func dueRepeats(on day: Day) -> (entries: [LedgerEntry], rules: [RepeatRule]) {
        var entries: [LedgerEntry] = [], rules: [RepeatRule] = []
        for var rule in repeats {
            guard rule.next <= day else { continue }
            if !isPaused(rule) { entries += rule.entries(through: day) }
            rule.doneThrough = day
            rules.append(rule)
        }
        guard !entries.isEmpty else { return ([], rules) }
        let known = Set(self.entries.map(\.id))
        return (capped(entries.filter { !known.contains($0.id) }), rules)
    }

    private func comingRepeats(after day: Day) -> [LedgerEntry] {
        capped(repeats.filter { !isPaused($0) }.flatMap { $0.entries(through: day.inMonth.lastDay) }.filter { $0.day > day })
    }

    /// Repeating entries later in the same month as `day`.
    public func stillToCome(after day: Day) -> StillToCome {
        let coming = comingRepeats(after: day), mine = coming.filter { owner(of: $0) == .mine }
        return StillToCome(count: coming.count, spent: mine.map(\.spent).sum(), received: mine.map(\.received).sum())
    }

    /// Instalments and repeating spending due later in the same month as `day`, in all categories or only these.
    public func stillDue(after day: Day, in categoryIDs: Set<UUID>? = nil) -> Money {
        let coming = comingRepeats(after: day).filter { entry in
            owner(of: entry) == .mine && (categoryIDs.map { ids in entry.categoryID.map(ids.contains) ?? false } ?? true)
        }
        return emiStillDue(after: day, in: categoryIDs) + coming.map(\.spent).sum()
    }

    /// What a repeat adds, to change it. Its day is that of the next one.
    public func draft(editing rule: RepeatRule) -> EntryDraft {
        var draft = EntryDraft(id: rule.id, kind: rule.entry.kind, day: rule.next)
        draft.fill(from: rule.entry)
        draft.repeats = RepeatTerms(rule.frequency, last: rule.last)
        return draft
    }
}

extension EntryTemplate {
    /// An expense that goes to a loan, and pays it off.
    public var paysLoan: Bool { kind == .expense && toAccountID != nil }
}
