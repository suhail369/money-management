import Foundation

/// One credit limit: a single card, or several cards sharing it.
public struct CreditLine: Hashable, Sendable {
    public enum ID: Hashable, Sendable { case account(UUID), limitGroup(UUID) }

    public let id: ID
    public let limit: Money
    /// Everything blocking the limit, including EMI instalments still to come.
    public let used: Money
    public let emiToCome: Money
    public var left: Money { limit - used }
    /// How much of the limit is used, as a whole percentage. Nil without a limit.
    public var percentUsed: String? { limit > .zero ? (Double(max(.zero, used).paise) / Double(limit.paise)).asPercent : nil }
    /// What is owed so far, without future EMI instalments.
    public var dues: Money { max(min(used, .zero), used - emiToCome) }
    /// False when less is used than the EMI still to come. Then the bank doesn't block all of it, and `dues` may be too low.
    public var holdsEMI: Bool { emiToCome == .zero || emiToCome <= used }
}

extension Ledger {
    // MARK: Already in the confirmed figure?

    public func latestCheckpoint(for target: Checkpoint.Target) -> Checkpoint? { latest[target] }

    /// The checkpoint that decides one side of an entry: the account's own, or its limit group's.
    public func decidingCheckpoint(for accountID: UUID) -> Checkpoint? {
        latest[target(for: accountID)]
    }

    /// True when the entry is dated the day the figure was confirmed but added later, and nobody has said which it is.
    public func needsInclusionAnswer(_ entry: LedgerEntry, side: LedgerEntry.Side) -> Bool {
        guard let accountID = side == .from ? entry.accountID : entry.toAccountID,
              let checkpoint = decidingCheckpoint(for: accountID) else { return false }
        let choice = side == .from ? entry.fromChoice : entry.toChoice
        return choice?.checkpointID != checkpoint.id && !entry.isImported && !entry.addsItself
            && entry.day == checkpoint.day && entry.createdAt > checkpoint.at
    }

    /// True when the figure confirmed last already has this side of the entry in it.
    public func isIncluded(_ entry: LedgerEntry, _ side: LedgerEntry.Side) -> Bool {
        guard let accountID = side == .from ? entry.accountID : entry.toAccountID, let checkpoint = decidingCheckpoint(for: accountID) else { return false }
        return isIncluded(entry, side == .from ? entry.fromChoice : entry.toChoice, in: checkpoint)
    }

    private func isIncluded(_ entry: LedgerEntry, _ choice: InclusionChoice?, in checkpoint: Checkpoint) -> Bool {
        if let choice, choice.checkpointID == checkpoint.id { return choice.isIncluded }
        if entry.day != checkpoint.day { return entry.day < checkpoint.day }
        // An instalment or repeating entry adds itself, so when that was says nothing.
        return entry.isImported || entry.addsItself || entry.createdAt <= checkpoint.at
    }

    /// Adds up `effect` for every side of an entry that touches `accountIDs` after the checkpoint.
    private func change(since checkpoint: Checkpoint, on day: Day, touching accountIDs: Set<UUID>,
                        effect: (LedgerEntry, LedgerEntry.Side) -> Money) -> Money {
        var total = Money.zero
        for entry in activity where entry.day <= day {
            if accountIDs.contains(entry.accountID), !isIncluded(entry, entry.fromChoice, in: checkpoint) { total += effect(entry, .from) }
            if entry.kind == .transfer, let to = entry.toAccountID, accountIDs.contains(to), !isIncluded(entry, entry.toChoice, in: checkpoint) {
                total += effect(entry, .to)
            }
        }
        return total
    }

    /// How much one side of an entry adds to the account's money. What was bought on EMI is owed one instalment at a time.
    static func moneyIn(_ entry: LedgerEntry, _ side: LedgerEntry.Side) -> Money {
        if entry.isEMIPurchase { return .zero }
        return switch (entry.kind, side) {
        case (.expense, _): -entry.amount
        case (.income, _), (.refund, _), (.transfer, .to): entry.amount
        case (.transfer, .from): -(entry.amount + entry.fee)
        }
    }

    /// How much one side of an entry adds to a card's available limit.
    private func availableIn(_ entry: LedgerEntry, _ side: LedgerEntry.Side) -> Money {
        // The whole price is blocked at once, so an instalment only takes its interest.
        if entry.isEMIPurchase { return -entry.amount }
        if let link = entry.emi, let plan = plansByID[link.planID] {
            return -(plan.instalments.first { $0.number == link.number }?.interest ?? .zero)
        }
        return Self.moneyIn(entry, side)
    }

    /// What one side of an entry adds to its account's balance, or to its card's available limit.
    func effect(of entry: LedgerEntry, _ side: LedgerEntry.Side) -> Money {
        let account = side == .from ? entry.accountID : entry.toAccountID
        return self.account(account)?.group == .creditCard ? availableIn(entry, side) : Self.moneyIn(entry, side)
    }

    /// What an entry changes across these accounts together. Moving money between two of them only costs the fee.
    public func effect(of entry: LedgerEntry, on accountIDs: Set<UUID>) -> Money {
        var total = accountIDs.contains(entry.accountID) ? effect(of: entry, .from) : .zero
        if let to = entry.toAccountID, accountIDs.contains(to) { total += effect(of: entry, .to) }
        return total
    }

    // MARK: Accounts

    /// Money in an account, or nil when it was never confirmed. Cards use `creditLine` instead.
    public func balance(of accountID: UUID, on day: Day) -> Money? {
        guard accountsByID[accountID]?.group != .creditCard, let checkpoint = latest[.account(accountID)] else { return nil }
        return checkpoint.amount + change(since: checkpoint, on: day, touching: [accountID], effect: Self.moneyIn)
    }

    // MARK: Cards

    /// Limits in account order, a shared one listed once. Hidden cards are left out.
    public var creditLineIDs: [CreditLine.ID] {
        var seen = Set<CreditLine.ID>()
        return accounts.filter { $0.group == .creditCard && !$0.isHidden }
            .map { $0.limitGroupID.map(CreditLine.ID.limitGroup) ?? .account($0.id) }
            .filter { seen.insert($0).inserted }
    }

    public func cards(in id: CreditLine.ID) -> [Account] {
        accounts.filter { card in
            guard card.group == .creditCard else { return false }
            switch id {
            case .account(let accountID): return card.id == accountID && card.limitGroupID == nil
            case .limitGroup(let groupID): return card.limitGroupID == groupID
            }
        }
    }

    /// Limit used, left and owed, or nil when the available limit was never confirmed.
    public func creditLine(_ id: CreditLine.ID, on day: Day) -> CreditLine? {
        let cardIDs = Set(cards(in: id).map(\.id))
        let limit: Money?, target: Checkpoint.Target
        switch id {
        case .account(let accountID): (limit, target) = (accountsByID[accountID]?.creditLimit, .account(accountID))
        case .limitGroup(let groupID): (limit, target) = (groups.first { $0.id == groupID }?.limit, .limitGroup(groupID))
        }
        guard let limit, limit > .zero, !cardIDs.isEmpty, let checkpoint = latest[target] else { return nil }

        let used = limit - checkpoint.amount - change(since: checkpoint, on: day, touching: cardIDs, effect: availableIn)
        let emiToCome = plans.filter { cardIDs.contains($0.cardID) && $0.purchaseDay <= day }
            .flatMap { $0.instalments(after: day) }.map(\.principal).sum()
        return CreditLine(id: id, limit: limit, used: used, emiToCome: emiToCome)
    }

    /// Amount owed on one card of a shared limit, if the user chose to track it.
    public func amountOwed(onGroupedCard cardID: UUID, on day: Day) -> Money? {
        guard accountsByID[cardID]?.limitGroupID != nil, let checkpoint = latest[.cardOwed(cardID)] else { return nil }
        return checkpoint.amount + change(since: checkpoint, on: day, touching: [cardID]) { -Self.moneyIn($0, $1) }
    }
}
