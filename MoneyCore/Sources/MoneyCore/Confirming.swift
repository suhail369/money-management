import Foundation

/// One side of an entry the user can tick off against the bank's figure.
public struct ReviewItem: Identifiable, Hashable, Sendable {
    public struct ID: Hashable, Sendable {
        public let entryID: UUID
        public let side: LedgerEntry.Side

        public init(entryID: UUID, side: LedgerEntry.Side) {
            self.entryID = entryID
            self.side = side
        }
    }

    public let entry: LedgerEntry
    public let side: LedgerEntry.Side
    /// What it adds to the balance or available limit.
    public let effect: Money
    /// True when the last confirmation marked it as not processed yet.
    public let wasPending: Bool
    public var id: ID { ID(entryID: entry.id, side: side) }
}

extension Ledger {
    /// The figure the app expects the bank to show, or nil when it was never confirmed.
    public func figure(for target: Checkpoint.Target, on day: Day) -> Money? {
        switch target {
        case .account(let id):
            accountsByID[id]?.group == .creditCard ? creditLine(.account(id), on: day)?.left : balance(of: id, on: day)
        case .limitGroup(let id): creditLine(.limitGroup(id), on: day)?.left
        case .cardOwed(let id): amountOwed(onGroupedCard: id, on: day)
        }
    }

    /// Entries the bank may not have processed yet, newest first: the last few days, and any still marked as pending.
    public func reviewItems(for target: Checkpoint.Target, on day: Day, withinDays days: Int = 5) -> [ReviewItem] {
        let accountIDs: Set<UUID>
        switch target {
        case .account(let id): accountIDs = [id]
        case .limitGroup(let id): accountIDs = Set(cards(in: .limitGroup(id)).map(\.id))
        // An entry keeps one answer per side, and on a grouped card that belongs to the shared limit.
        case .cardOwed: return []
        }
        let checkpointID = latest[target]?.id
        let firstDay = day.adding(days: -days)

        var items: [ReviewItem] = []
        for entry in entries where entry.day <= day {
            for side in [LedgerEntry.Side.from, .to] {
                guard let accountID = side == .from ? entry.accountID : entry.toAccountID, accountIDs.contains(accountID) else { continue }
                let choice = side == .from ? entry.fromChoice : entry.toChoice
                let isPending = choice.map { $0.checkpointID == checkpointID && !$0.isIncluded } ?? false
                guard isPending || entry.day >= firstDay else { continue }
                items.append(ReviewItem(entry: entry, side: side, effect: effect(of: entry, side), wasPending: isPending))
            }
        }
        return items.sorted { ($0.entry.day, $0.entry.createdAt) > ($1.entry.day, $1.entry.createdAt) }
    }
}

/// Cleans an amount while it is being typed or pasted, and groups it the Indian way.
public struct AmountInput: Hashable, Sendable {
    /// Such as `1,20,000.5`. Empty when there are no digits.
    public let text: String
    /// Nil when nothing was typed.
    public let money: Money?

    public init(_ raw: String) {
        let kept = raw.filter { ("0"..."9").contains($0) || $0 == "." }
        guard kept.contains(where: { $0 != "." }) else {
            (text, money) = ("", nil)
            return
        }
        let point = kept.firstIndex(of: ".") ?? kept.endIndex
        let rupees = Int64(kept[..<point].drop { $0 == "0" }.prefix(9)) ?? 0
        let fraction = kept[point...].filter { $0 != "." }.prefix(2)
        let whole = Money(rupees: rupees)
        text = whole.parts.whole + (point == kept.endIndex ? "" : ".\(fraction)")
        money = whole + Money(paise: Int64(fraction.padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0)
    }

    public init(_ amount: Money) {
        self.init(amount.isNegative ? (-amount).formatted() : amount.formatted())
    }
}
