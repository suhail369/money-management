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

    public init(id: ID, limit: Money, used: Money, emiToCome: Money = .zero) {
        (self.id, self.limit, self.used, self.emiToCome) = (id, limit, used, emiToCome)
    }
}

/// One limit for several cards, as far as the app knows it already.
public struct SharedLimit: Hashable, Sendable {
    /// The one that is there. Nil for a new one.
    public let group: LimitGroup?
    public let name: String
    /// Nil when none of the cards has a limit.
    public let limit: Money?
    /// Nil when what is left of this limit was never confirmed.
    public let used: Money?

    /// What is left when the limit is this, or as it is known. Nil when that is unknown or below zero.
    public func left(of limit: Money?) -> Money? { limit.flatMap { limit in used.flatMap { $0 <= limit ? limit - $0 : nil } } }
    public var left: Money? { left(of: limit) }

    public init(group: LimitGroup?, name: String, limit: Money?, used: Money?) {
        (self.group, self.name, self.limit, self.used) = (group, name, limit, used)
    }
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
            if let to = entry.toAccountID, accountIDs.contains(to), !isIncluded(entry, entry.toChoice, in: checkpoint) {
                total += effect(entry, .to)
            }
        }
        return total
    }

    /// How much one side of an entry adds to the account's money. What was bought on EMI is owed one instalment at a time.
    static func moneyIn(_ entry: LedgerEntry, _ side: LedgerEntry.Side) -> Money {
        if entry.isEMIPurchase { return .zero }
        return switch (entry.kind, side) {
        case (.expense, .from): -entry.amount
        // An expense that goes to an account pays off a loan.
        case (.income, _), (.refund, _), (.transfer, .to), (.expense, .to): entry.amount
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

    /// Money in an account, or nil when it was never confirmed. Cards use `creditLine` instead. A loan with details also has its interest in it.
    public func balance(of accountID: UUID, on day: Day) -> Money? {
        guard accountsByID[accountID]?.group != .creditCard, let checkpoint = latest[.account(accountID)] else { return nil }
        if let loan = loansByID[accountID], let run = run(of: loan, through: day) { return -run.owed }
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

        let used = used(of: limit, since: checkpoint, cardIDs, on: day)
        let emiToCome = plans.filter { cardIDs.contains($0.cardID) && $0.purchaseDay <= day }
            .flatMap { $0.instalments(after: day) }.map(\.principal).sum()
        return CreditLine(id: id, limit: limit, used: used, emiToCome: emiToCome)
    }

    private func used(of limit: Money, since checkpoint: Checkpoint, _ cardIDs: Set<UUID>, on day: Day) -> Money {
        limit - checkpoint.amount - change(since: checkpoint, on: day, touching: cardIDs, effect: availableIn)
    }

    // MARK: Cards that share a limit

    /// This card and those that have one limit with it.
    public func cardsSharing(with cardID: UUID) -> Set<UUID> {
        guard let groupID = accountsByID[cardID]?.limitGroupID else { return [cardID] }
        return Set(cards(in: .limitGroup(groupID)).map(\.id))
    }

    /// Where a card's limit is now, after it started or stopped sharing. Nil when that limit is gone.
    public func lineNow(_ id: CreditLine.ID) -> CreditLine.ID? {
        switch id {
        case .account(let cardID): accountsByID[cardID].map { $0.limitGroupID.map { .limitGroup($0) } ?? id }
        case .limitGroup(let groupID): groups.contains { $0.id == groupID } ? id : nil
        }
    }

    /// What these cards would have as one limit. `groupID` is the shared limit that is being changed.
    /// A bank shows the same figure on every card that shares, so the newest one counts for all of them.
    public func sharedLimit(of cardIDs: Set<UUID>, keeping groupID: UUID? = nil, on day: Day) -> SharedLimit {
        let cards = accounts.filter { cardIDs.contains($0.id) }
        let group = groups.first { $0.id == groupID } ?? groups.first { group in cards.contains { $0.limitGroupID == group.id } }
        let limit = group?.limit ?? cards.map(\.creditLimit).filter { $0 > .zero }.max()
        let checkpoint = if let group { latest[.limitGroup(group.id)] } else {
            // A card with a smaller limit shows something else.
            cards.filter { $0.creditLimit == limit }.compactMap { latest[.account($0.id)] }.max { $0.at < $1.at }
        }
        let used = if let limit, let checkpoint { used(of: limit, since: checkpoint, cardIDs, on: day) } else { nil as Money? }
        // A name the app made changes with the cards.
        let isOwnName = group.map { $0.name != LimitGroup.name(for: self.cards(in: .limitGroup($0.id)).map(\.name)) } ?? false
        return SharedLimit(group: group, name: isOwnName ? group?.name ?? "" : LimitGroup.name(for: cards.map(\.name)), limit: limit, used: used)
    }

    /// Amount owed on one card of a shared limit, if the user chose to track it.
    public func amountOwed(onGroupedCard cardID: UUID, on day: Day) -> Money? {
        guard accountsByID[cardID]?.limitGroupID != nil, let checkpoint = latest[.cardOwed(cardID)] else { return nil }
        return checkpoint.amount + change(since: checkpoint, on: day, touching: [cardID]) { -Self.moneyIn($0, $1) }
    }
}
