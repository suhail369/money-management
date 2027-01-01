import Foundation
import MoneyCore

/// Everything the app stores, at one moment. The same contents are always in the same order, so two of them can be compared.
public struct MoneyState: Equatable, Sendable {
    struct Reward: Hashable, Sendable {
        let days: Int
        /// First day of the streak it was last celebrated in.
        let streakStart: Day
    }

    /// In the user's order, like the categories.
    var accounts: [Account] = []
    var groups: [LimitGroup] = []
    var checkpoints: [Checkpoint] = []
    /// How far the app was off when a figure was confirmed. None for the first one.
    var corrections: [UUID: Money] = [:]
    var entries: [LedgerEntry] = []
    var categories: [MoneyCategory] = []
    var plans: [EMIPlan] = []
    var billAnswers: [BillAnswer] = []
    var repeats: [RepeatRule] = []
    var loans: [Loan] = []
    var pastSubscriptions: [PastSubscription] = []
    /// In the order they were starred.
    var stars: [Star] = []
    var budgets: [Budget] = []
    /// Days the user said nothing avoidable was spent on.
    var noSpendDays: [Day] = []
    var rewards: [Reward] = []

    var ledger: Ledger {
        Ledger(accounts: accounts, groups: groups, entries: entries, checkpoints: checkpoints, plans: plans, billAnswers: billAnswers, repeats: repeats, loans: loans)
    }

    var photoIDs: Set<UUID> { Set(entries.flatMap(\.photoIDs) + plans.flatMap(\.photoIDs)) }

    /// Nothing worth a backup.
    var isEmpty: Bool { accounts.isEmpty && entries.isEmpty && categories.isEmpty && budgets.isEmpty && noSpendDays.isEmpty && pastSubscriptions.isEmpty }

    /// What the widgets show from `today` on, as long as the user changes nothing. Instalments and repeating entries come in on their day, by the same rules as in the app.
    /// Empty without an account, because then there is nothing to show.
    func glances(from today: Day, days: Int) -> [Glance] {
        guard accounts.contains(where: { !$0.isHidden }) else { return [] }
        let budgets = BudgetPlan(budgets)
        var state = self, ledger = ledger
        return (0..<days).map { offset in
            let day = today.adding(days: offset)
            if let next = try? state.after(.dayCame, at: Moment(now: day.date(), today: day, id: UUID())), next != state { (state, ledger) = (next, next.ledger) }
            return Glance(ledger: ledger, budgets: budgets, today: day)
        }
    }

    /// Puts everything in its fixed order.
    mutating func tidy() {
        groups.keepSorted { ($0.name, $0.id) < ($1.name, $1.id) }
        checkpoints.keepSorted { ($0.at, $0.id) < ($1.at, $1.id) }
        entries.keepSorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        plans.keepSorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        billAnswers.keepSorted { ($0.month, $0.id) < ($1.month, $1.id) }
        repeats.keepSorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        loans.keepSorted { $0.id < $1.id }
        pastSubscriptions.keepSorted { ($0.since, $0.id) < ($1.since, $1.id) }
        stars.keepSorted { ($0.addedAt, $0.id) < ($1.addedAt, $1.id) }
        budgets = BudgetPlan(budgets).all
        noSpendDays.keepSorted(by: <)
        rewards.keepSorted { $0.days < $1.days }
        if corrections.count > 0 {
            let known = Set(checkpoints.map(\.id))
            corrections = corrections.filter { known.contains($0.key) }
        }
    }
}

extension Array {
    /// Leaves an array that is in order untouched. Then it still shares its memory with the state before, which makes comparing the two instant.
    fileprivate mutating func keepSorted(by isBefore: (Element, Element) -> Bool) {
        if zip(self, dropFirst()).contains(where: { isBefore($1, $0) }) { sort(by: isBefore) }
    }
}

extension Array where Element: Identifiable {
    /// Replaces those with the same ID, and adds the others at the end.
    mutating func put(_ new: [Element]) {
        if new.count == 1 {
            if let place = firstIndex(where: { $0.id == new[0].id }) { self[place] = new[0] } else { append(new[0]) }
            return
        }
        var places = Dictionary(enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        for element in new {
            if let place = places[element.id] {
                self[place] = element
            } else {
                places[element.id] = count
                append(element)
            }
        }
    }
}
