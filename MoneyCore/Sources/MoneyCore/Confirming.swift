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

extension CreditLine.ID {
    public var target: Checkpoint.Target {
        switch self {
        case .account(let id): .account(id)
        case .limitGroup(let id): .limitGroup(id)
        }
    }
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
        let checkpoint = latest[target]
        let firstDay = day.adding(days: -days)

        var items: [ReviewItem] = []
        for entry in activity where entry.day <= day && !entry.isInstalment {
            for side in [LedgerEntry.Side.from, .to] {
                guard let accountID = side == .from ? entry.accountID : entry.toAccountID, accountIDs.contains(accountID) else { continue }
                let choice = side == .from ? entry.fromChoice : entry.toChoice
                // Unticked while confirming. An entry added later was only left out of that figure because it is newer.
                let isPending = checkpoint.map { choice?.checkpointID == $0.id && choice?.isIncluded == false && entry.createdAt <= $0.at } ?? false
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
    public let value: Decimal?

    public init(_ raw: String, decimals: Int = 2) {
        let kept = raw.filter { ("0"..."9").contains($0) || $0 == "." }
        guard kept.contains(where: { $0 != "." }) else {
            (text, value) = ("", nil)
            return
        }
        let point = kept.firstIndex(of: ".") ?? kept.endIndex
        let rupees = Int64(kept[..<point].drop { $0 == "0" }.prefix(9)) ?? 0
        let fraction = kept[point...].filter { $0 != "." }.prefix(decimals)
        text = Money(rupees: rupees).parts.whole + (point == kept.endIndex ? "" : ".\(fraction)")
        value = Decimal(rupees) + Decimal(sign: .plus, exponent: -fraction.count, significand: Decimal(Int64(fraction) ?? 0))
    }

    /// Whole paise.
    public var money: Money? { value.map { Money(paise: NSDecimalNumber(decimal: ($0 * 100).rounded(0)).int64Value) } }

    /// One key press or paste in a text field. `range` and the returned cursor count characters from the start.
    public static func edit(_ text: String, replacing range: Range<Int>, with new: String, decimals: Int = 2) -> (input: AmountInput, cursor: Int) {
        let old = Array(text)
        var start = min(range.lowerBound, old.count)
        let end = min(max(range.upperBound, start), old.count)
        if new.isEmpty, old[start..<end].elementsEqual(","), start > 0 { start -= 1 }

        let tail = old[end...]
        let input = AmountInput(String(old[..<start]) + new + String(tail), decimals: decimals)
        // Commas move, so the cursor is placed by how many digits stay to its right.
        var toTheRight = tail.filter { $0 != "," }.count
        var cursor = input.text.count
        for character in input.text.reversed() where toTheRight > 0 {
            cursor -= 1
            if character != "," { toTheRight -= 1 }
        }
        return (input, cursor)
    }

    public init(_ amount: Money) { self.init(amount.decimal.magnitude) }

    /// With none or at least two decimals.
    public init(_ value: Decimal, decimals: Int = 2) { self.init(value.grouped(decimals: decimals), decimals: decimals) }
}
