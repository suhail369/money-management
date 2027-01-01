import Foundation

/// What happens to what is on an account that is deleted.
public enum AccountRemoval: Hashable, Sendable {
    /// It goes too, also transfers to and from other accounts. Only what was paid to a loan stays, as spending.
    case withEntries
    /// It goes to another account first.
    case movingEntries(to: UUID)
}

/// What is on an account, and what the user has to decide about before it goes. The instalments of an EMI aren't counted as entries.
public struct AccountContents: Hashable, Sendable {
    public let entries, plans, repeats: Int
    /// Nil without entries and EMIs.
    public let days: ClosedRange<Day>?
    /// Only on a loan: what was paid to it, and what still repeats. Nothing to decide, because the first always stays as spending and the second always stops.
    public let loanPayments, loanRepeats: Int

    public init(entries: Int, plans: Int, repeats: Int, days: ClosedRange<Day>?, loanPayments: Int = 0, loanRepeats: Int = 0) {
        (self.entries, self.plans, self.repeats, self.days) = (entries, plans, repeats, days)
        (self.loanPayments, self.loanRepeats) = (loanPayments, loanRepeats)
    }

    public var isEmpty: Bool { entries + plans + repeats == 0 }
}

/// A balance or limit that isn't the same after a change.
public struct FigureChange: Hashable, Sendable {
    public let target: Checkpoint.Target
    public let before, after: Money

    public init(target: Checkpoint.Target, before: Money, after: Money) { (self.target, self.before, self.after) = (target, before, after) }
}

extension Ledger {
    public func contents(of accountID: UUID) -> AccountContents {
        let all = activity.filter { !$0.isInstalment && $0.uses(accountID) }, own = all.filter { !($0.paysLoan && $0.toAccountID == accountID) }
        let days = own.map(\.day), plans = plans.count { $0.cardID == accountID }
        let allRepeats = repeats.filter { $0.entry.uses(accountID) }, loanRepeats = allRepeats.count { $0.entry.paysLoan && $0.entry.toAccountID == accountID }
        return AccountContents(entries: own.count - plans, plans: plans, repeats: allRepeats.count - loanRepeats, days: days.min().map { $0...days.max()! },
                               loanPayments: all.count - own.count, loanRepeats: loanRepeats)
    }

    /// Where the entries of an account can go. A card's only to another card, because of its EMIs and bills.
    public func placesToMove(from accountID: UUID) -> [Account] {
        guard let account = account(accountID) else { return [] }
        return accounts.filter { $0.id != accountID && !$0.isHidden && ($0.group == .creditCard) == (account.group == .creditCard) }
    }

    /// Everything that is left without this account.
    public func removing(_ accountID: UUID, _ removal: AccountRemoval) -> Ledger {
        let place: UUID? = if case .movingEntries(let id) = removal { id } else { nil }
        var plans = plans.compactMap { $0.moved(from: accountID, to: place) }
        let planIDs = Set(plans.map(\.id))
        // One that goes with this account, but not its EMI on another card, must not be added again.
        for link in entries.filter({ $0.moved(from: accountID, to: place) == nil }).compactMap(\.emi) {
            if let index = plans.firstIndex(where: { $0.id == link.planID }) { plans[index].skipped.insert(link.number) }
        }
        return Ledger(accounts: accounts.filter { $0.id != accountID },
                      groups: groups.filter { group in accounts.contains { $0.id != accountID && $0.limitGroupID == group.id } },
                      entries: entries.compactMap { entry in
                          var entry = entry.moved(from: accountID, to: place)
                          // An instalment that was paid from another account stays there, without its EMI.
                          if let link = entry?.emi, !planIDs.contains(link.planID) { entry?.emi = nil }
                          return entry
                      },
                      checkpoints: checkpoints.filter { checkpoint in
                          switch checkpoint.target {
                          case .account(let id), .cardOwed(let id): id != accountID
                          case .limitGroup(let id): accounts.contains { $0.id != accountID && $0.limitGroupID == id }
                          }
                      },
                      plans: plans,
                      billAnswers: billAnswers.filter { $0.cardID != accountID },
                      repeats: repeats.compactMap { $0.moved(from: accountID, to: place) },
                      loans: loans.filter { $0.id != accountID })
    }

    /// The balances and limits, of accounts in both, that differ between this and `other`.
    public func figuresChanged(in other: Ledger, on day: Day) -> [FigureChange] {
        let targets = other.accounts.filter { $0.group != .creditCard }.map { Checkpoint.Target.account($0.id) } + other.creditLineIDs.map(\.target)
        return targets.compactMap { target -> FigureChange? in
            guard let before = figure(for: target, on: day), let after = other.figure(for: target, on: day), before != after else { return nil }
            return FigureChange(target: target, before: before, after: after)
        }
    }
}

// Each is nil when nothing is left of it: there is no other place, or it would go from an account to itself.

extension LedgerEntry {
    public func uses(_ accountID: UUID) -> Bool { self.accountID == accountID || toAccountID == accountID }

    func moved(from old: UUID, to new: UUID?) -> LedgerEntry? {
        guard uses(old) else { return self }
        var entry = self
        // The loan is gone, but the money was spent.
        if paysLoan, toAccountID == old, accountID != old {
            (entry.toAccountID, entry.toChoice) = (nil, nil)
            return entry
        }
        guard let new else { return nil }
        if accountID == old { entry.accountID = new }
        if toAccountID == old { entry.toAccountID = new }
        guard entry.accountID == entry.toAccountID else { return entry }
        // The fee was really spent.
        guard fee > .zero else { return nil }
        (entry.kind, entry.amount, entry.fee, entry.toAccountID, entry.toChoice) = (.expense, fee, .zero, nil, nil)
        return entry
    }
}

extension EMIPlan {
    func moved(from old: UUID, to new: UUID?) -> EMIPlan? {
        guard cardID == old else { return self }
        guard let new else { return nil }
        var plan = self
        plan.cardID = new
        return plan
    }
}

extension EntryTemplate {
    func moved(from old: UUID, to new: UUID?) -> EntryTemplate? {
        guard uses(old) else { return self }
        // There is nothing left to pay off.
        guard let new, !(kind == .expense && toAccountID == old) else { return nil }
        var entry = self
        if accountID == old { entry.accountID = new }
        if toAccountID == old { entry.toAccountID = new }
        return entry.accountID == entry.toAccountID ? nil : entry
    }
}

extension RepeatRule {
    func moved(from old: UUID, to new: UUID?) -> RepeatRule? {
        guard let entry = entry.moved(from: old, to: new) else { return nil }
        var rule = self
        rule.entry = entry
        return rule
    }
}

extension Star {
    public func moved(from old: UUID, to new: UUID?) -> Star? {
        guard let entry = entry.moved(from: old, to: new) else { return nil }
        var star = self
        star.entry = entry
        return star
    }
}
