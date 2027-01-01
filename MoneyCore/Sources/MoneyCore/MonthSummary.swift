import Foundation

/// A month to look back at: what changed, where most of it went, and where money could be saved.
public struct MonthSummary: Sendable {
    /// The month next to the one before it.
    public struct Comparison: Hashable, Sendable {
        /// The days that are compared: whole months, or as far as today is.
        public let days, earlierDays: ClosedRange<Day>
        public let isWholeMonth: Bool
        /// More than before, or less with a minus.
        public let difference: Money
        /// Nil when nothing was spent before.
        public let percent: String?
        /// Main categories that moved, the most first.
        public let changes: [Change]
    }

    public struct Change: Identifiable, Hashable, Sendable {
        public let topic: Stats.Topic
        public let now, before: Money
        /// The sub-category behind most of it.
        public let mostly: UUID?
        public var id: Stats.Topic { topic }
        public var difference: Money { now - before }
    }

    /// The biggest tenth of all spends.
    public struct Biggest: Hashable, Sendable {
        /// Biggest first.
        public let entries: [LedgerEntry]
        /// Of all spends in the month.
        public let count: Int
        /// Their part of what all spends cost, from 0 to 1.
        public let share: Double
        public var percent: String { share.asPercent }
    }

    public struct Idea: Identifiable, Hashable, Sendable {
        public enum Reason: Hashable, Sendable {
            /// More in this category than in a usual month.
            case aboveUsual(UUID, spent: Money, usual: Money, oneOffs: [LedgerEntry])
            /// There was a month with less.
            case lowerBefore(UUID, spent: Money, lowest: Money, in: Month, oneOffs: [LedgerEntry])
            /// The same small thing again and again.
            case habit(name: String, topic: Stats.Topic, times: Int, amount: Money, months: ClosedRange<Month>)
            case regularPayments([Payment])
        }

        public struct Payment: Hashable, Sendable {
            public let name: String
            /// Its note.
            public let topic: Stats.Topic
            public let amount: Money
        }

        public let reason: Reason
        /// In one month.
        public let saves: Money
        public var id: Reason { reason }
    }

    public let month: Month
    /// The same as in Stats.
    public let spent: Money
    /// Nil when there is no month before it.
    public let comparison: Comparison?
    /// Nil when there are only a few.
    public let biggest: Biggest?
    /// The one that saves most first.
    public let ideas: [Idea]
    /// Enough earlier months to know what is usual.
    public let knowsUsual: Bool

    public init(ledger: Ledger, categories: CategoryTree, month: Month, today: Day) {
        self.init(Stats(ledger: ledger, categories: categories, kind: .expense), categories: categories, month: month, today: today)
    }

    /// `stats` is about spending.
    public init(_ stats: Stats, categories: CategoryTree, month: Month, today: Day) {
        self.month = month
        spent = stats.total(in: .month(month))
        biggest = Biggest(stats.parts(in: .month(month)).filter(\.isSpend).map(\.entry))

        // A month to come has nothing to say yet, and the first one has nothing before it.
        let first = stats.firstDay?.inMonth ?? month, hasBegun = month <= today.inMonth
        comparison = hasBegun && first < month ? Comparison(stats, month: month, today: today) : nil

        // The first month usually began halfway.
        let past = (1...6).map { month.adding(-$0) }.filter { $0 > first }
        knowsUsual = hasBegun && past.count >= 3
        ideas = knowsUsual ? Ideas(stats, categories, month: month, past: past, isOver: today >= month.lastDay).best : []
    }
}

extension MonthSummary.Comparison {
    fileprivate init(_ stats: Stats, month: Month, today: Day) {
        let before = month.previous
        isWholeMonth = today >= month.lastDay
        days = month.firstDay...min(today, month.lastDay)
        earlierDays = before.firstDay...(isWholeMonth ? before.lastDay : Day(before.year, before.month, min(today.day, before.dayCount)))

        let parts = [days, earlierDays].map { stats.parts(in: .dates($0.lowerBound, $0.upperBound)) }
        let (now, then) = (parts[0].map(\.amount).sum(), parts[1].map(\.amount).sum())
        difference = now - then
        percent = then > .zero ? (Double(abs(difference.paise)) / Double(then.paise)).asPercent : nil

        let mains = parts.map { Dictionary(grouping: $0, by: \.main) }
        changes = Set(mains.flatMap(\.keys)).compactMap { topic -> MonthSummary.Change? in
            let inside = mains.map { $0[topic] ?? [] }, amounts = inside.map { $0.map(\.amount).sum() }
            guard amounts[0] != amounts[1] else { return nil }
            return .init(topic: topic, now: amounts[0], before: amounts[1], mostly: Self.mostly(topic, now: inside[0], before: inside[1], amounts[0] - amounts[1]))
        }
        .sorted { a, b in
            let sizes = (abs(a.difference.paise), abs(b.difference.paise))
            return sizes.0 == sizes.1 ? stats.place(a.topic) < stats.place(b.topic) : sizes.0 > sizes.1
        }
    }

    /// The sub-category that moved the same way by more than half as much.
    private static func mostly(_ main: Stats.Topic, now: [Stats.Part], before: [Stats.Part], _ difference: Money) -> UUID? {
        var moved: [UUID: Int64] = [:]
        for part in now { if let id = part.categoryID { moved[id, default: 0] += part.amount.paise } }
        for part in before { if let id = part.categoryID { moved[id, default: 0] -= part.amount.paise } }
        let sign = difference.paise.signum()
        guard let most = moved.max(by: { ($0.value * sign, $0.key.uuidString) < ($1.value * sign, $1.key.uuidString) }) else { return nil }
        return .category(most.key) != main && most.value * sign * 2 > difference.paise * sign ? most.key : nil
    }
}

extension MonthSummary.Biggest {
    /// Nil below ten, where a tenth isn't even one.
    fileprivate init?(_ spends: [LedgerEntry]) {
        guard spends.count >= 10 else { return nil }
        count = spends.count
        entries = Array(spends.newestFirst.enumerated().sorted { ($1.element.amount, $0.offset) < ($0.element.amount, $1.offset) }.map(\.element).prefix((count + 9) / 10))
        share = Double(entries.map(\.amount).sum().paise) / Double(spends.map(\.amount).sum().paise)
    }
}

/// Looks for what could be saved, in whole rupees, so that the figures in an idea add up. Only in spending the user calls avoidable, and only by what happened already.
private struct Ideas {
    private typealias Idea = MonthSummary.Idea

    let best: [MonthSummary.Idea]

    init(_ stats: Stats, _ categories: CategoryTree, month: Month, past: [Month], isOver: Bool) {
        let recent = (0..<3).map { month.adding(isOver ? -$0 : -$0 - 1) }
        let start = min(past.min()!, recent.min()!)
        // An instalment or a loan was decided on long ago.
        let parts = stats.parts(in: .dates(start.firstDay, month.lastDay)).filter { !$0.entry.isInstalment && !$0.entry.paysLoan }

        let byCategory = Dictionary(grouping: parts, by: \.categoryID), avoidable = categories.all.filter { $0.kind == .expense && $0.breaksStreak }
        let trends = avoidable.compactMap { category in byCategory[category.id].flatMap { Self.trend(of: category.id, $0, month, past) } }

        // What has an idea of its own isn't named again.
        let named = Set(trends.map(\.category)), habits = Set(avoidable.map(\.id)).subtracting(named)
        let subscriptions = Set(categories.all.filter { categories.fullName(of: $0).localizedCaseInsensitiveContains("subscription") }.map(\.id))
        let byNote = Dictionary(grouping: parts.filter { $0.isSpend && recent.contains($0.entry.day.inMonth) }) { NoteIndex.key($0.entry.note) }
            .filter { !$0.key.isEmpty }.sorted { $0.key < $1.key }
        let all = trends.map(\.idea)
            + byNote.compactMap { Self.habit($0.key, $0.value.filter { $0.categoryID.map(habits.contains) ?? false }.map(\.entry), recent) }
            + [Self.payments(byNote.map(\.value), in: subscriptions.union(avoidable.map(\.id)))].compactMap(\.self)
        best = all.enumerated().sorted { ($1.element.saves, $0.offset) < ($0.element.saves, $1.offset) }.prefix(5).map(\.element)
    }

    /// More than usual, or more than in the best month.
    private static func trend(of id: UUID, _ parts: [Stats.Part], _ month: Month, _ past: [Month]) -> (category: UUID, idea: Idea)? {
        let months = Dictionary(grouping: parts) { $0.entry.day.inMonth }
        // More money back than spent is as good as nothing.
        let before = past.map { month in (month: month, amount: max(.zero, (months[month] ?? []).map(\.amount).sum())) }
        let paid = before.filter { $0.amount > .zero }
        guard paid.count * 2 >= before.count, let now = months[month] else { return nil }

        let sorted = before.map(\.amount.paise).sorted(), usual = Money(paise: (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2).inWholeRupees
        // One spend bigger than a usual month says nothing about how the user usually spends.
        let isOneOff = { (part: Stats.Part) in part.isSpend && part.amount > usual }
        let oneOffs = now.filter(isOneOff).map(\.entry).newestFirst, rest = now.filter { !isOneOff($0) }, spent = rest.map(\.amount).sum().inWholeRupees
        let isWorthIt = { (saves: Money, whole: Money) in saves >= Money(rupees: 500) && saves * 5 >= whole }

        if isWorthIt(spent - usual, usual) {
            return (id, Idea(reason: .aboveUsual(id, spent: spent, usual: usual, oneOffs: oneOffs), saves: spent - usual))
        }
        let best = paid.min { ($0.amount, $1.month) < ($1.amount, $0.month) }!, lowest = best.amount.inWholeRupees
        guard rest.count(where: \.isSpend) >= 5, isWorthIt(spent - lowest, spent) else { return nil }
        return (id, Idea(reason: .lowerBefore(id, spent: spent, lowest: lowest, in: best.month, oneOffs: oneOffs), saves: spent - lowest))
    }

    private static func habit(_ note: String, _ entries: [LedgerEntry], _ months: [Month]) -> Idea? {
        let amount = entries.map(\.amount).sum()
        guard entries.count >= 6, Set(entries.map(\.day.inMonth)).count >= 2, amount >= Money(rupees: 600) else { return nil }
        let reason = Idea.Reason.habit(name: entries.usualNote, topic: .note(note), times: entries.count, amount: amount, months: months.min()!...months.max()!)
        // Half of it, in one of three months.
        return Idea(reason: reason, saves: Money(paise: amount.paise / 6))
    }

    /// Once in each month at the same price.
    private static func payments(_ notes: [[Stats.Part]], in categories: Set<UUID>) -> Idea? {
        let found = notes.filter { parts in
            parts.count == 3 && Set(parts.map(\.entry.day.inMonth)).count == 3 && Set(parts.map(\.amount)).count == 1
                && parts.allSatisfy { $0.categoryID.map(categories.contains) ?? false }
        }
        .map { Idea.Payment(name: $0.map(\.entry).usualNote, topic: .note(NoteIndex.key($0[0].entry.note)), amount: $0[0].amount) }
        .sorted { ($1.amount, $0.name) < ($0.amount, $1.name) }
        return found.isEmpty ? nil : Idea(reason: .regularPayments(found), saves: found.map(\.amount).sum())
    }
}
