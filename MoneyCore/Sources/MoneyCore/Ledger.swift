import CryptoKit
import Foundation

public enum AccountGroup: String, Codable, CaseIterable, Sendable {
    case cash, bank, creditCard, debitCard, savings, prepaid, investment, overdraft, loan, insurance, other

    /// Money you can spend today, shown as "In bank" on Home.
    public var isSpendable: Bool {
        switch self {
        case .cash, .bank, .debitCard, .savings, .prepaid: true
        case .creditCard, .investment, .overdraft, .loan, .insurance, .other: false
        }
    }

    public var title: String {
        switch self {
        case .cash: "Cash"
        case .bank: "Bank"
        case .creditCard: "Credit card"
        case .debitCard: "Debit card"
        case .savings: "Savings"
        case .prepaid: "Wallet"
        case .investment: "Investment"
        case .overdraft: "Overdraft"
        case .loan: "Loan"
        case .insurance: "Insurance"
        case .other: "Other"
        }
    }
}

public enum Owner: String, Codable, Sendable { case mine, family }

public struct Account: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var group: AccountGroup
    public var owner: Owner
    public var isHidden: Bool
    /// A card's own limit. Unused when the card belongs to a limit group.
    public var creditLimit: Money
    public var limitGroupID: UUID?

    public init(id: UUID = UUID(), name: String, group: AccountGroup, owner: Owner = .mine, isHidden: Bool = false,
                creditLimit: Money = .zero, limitGroupID: UUID? = nil) {
        self.id = id
        self.name = name
        self.group = group
        self.owner = owner
        self.isHidden = isHidden
        self.creditLimit = creditLimit
        self.limitGroupID = limitGroupID
    }
}

/// Cards that share one credit limit.
public struct LimitGroup: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var limit: Money

    public init(id: UUID = UUID(), name: String, limit: Money) {
        self.id = id
        self.name = name
        self.limit = limit
    }
}

/// A figure read from the bank and typed in by the user.
public struct Checkpoint: Identifiable, Hashable, Sendable {
    public enum Target: Hashable, Sendable {
        /// Balance of an account, or available limit of a card with its own limit.
        case account(UUID)
        /// Available limit shared by a group of cards.
        case limitGroup(UUID)
        /// Amount owed on one card inside a group. Separate, so an old available limit is never read as a debt.
        case cardOwed(UUID)
    }

    public var id: UUID
    public var target: Target
    public var day: Day
    public var at: Date
    public var amount: Money

    public init(id: UUID = UUID(), target: Target, day: Day, at: Date, amount: Money) {
        self.id = id
        self.target = target
        self.day = day
        self.at = at
        self.amount = amount
    }
}

/// The user's answer to "Already in that balance?", valid only for the checkpoint it was given for.
public struct InclusionChoice: Hashable, Codable, Sendable {
    public var checkpointID: UUID
    public var isIncluded: Bool

    public init(checkpointID: UUID, isIncluded: Bool) {
        self.checkpointID = checkpointID
        self.isIncluded = isIncluded
    }
}

public enum EntryKind: String, Codable, CaseIterable, Sendable {
    case expense, income, transfer, refund

    public var title: String { rawValue.capitalized }
}

public struct EMILink: Hashable, Codable, Sendable {
    public var planID: UUID
    /// 1 for the first instalment.
    public var number: Int

    public init(planID: UUID, number: Int) {
        self.planID = planID
        self.number = number
    }
}

public struct LedgerEntry: Identifiable, Hashable, Sendable {
    public enum Side: Hashable, Sendable { case from, to }

    public var id: UUID
    public var kind: EntryKind
    public var day: Day
    public var createdAt: Date
    public var amount: Money
    /// Only transfers have a fee. It is paid from `accountID`.
    public var fee: Money
    public var accountID: UUID
    public var toAccountID: UUID?
    public var categoryID: UUID?
    public var note: String
    /// Longer text kept with the entry. Never suggested.
    public var details: String
    public var fromChoice: InclusionChoice?
    public var toChoice: InclusionChoice?
    public var emi: EMILink?
    public var isImported: Bool

    public init(id: UUID = UUID(), kind: EntryKind, day: Day, createdAt: Date, amount: Money, fee: Money = .zero,
                accountID: UUID, toAccountID: UUID? = nil, categoryID: UUID? = nil, note: String = "", details: String = "",
                fromChoice: InclusionChoice? = nil, toChoice: InclusionChoice? = nil, emi: EMILink? = nil,
                isImported: Bool = false) {
        self.id = id
        self.kind = kind
        self.day = day
        self.createdAt = createdAt
        self.amount = amount
        self.fee = fee
        self.accountID = accountID
        self.toAccountID = toAccountID
        self.categoryID = categoryID
        self.note = note
        self.details = details
        self.fromChoice = fromChoice
        self.toChoice = toChoice
        self.emi = emi
        self.isImported = isImported
    }
}

public struct Instalment: Hashable, Sendable {
    public let number: Int
    public let day: Day
    public let amount: Money
    public let interest: Money
    public var principal: Money { amount - interest }
}

/// A purchase paid in monthly instalments. The full price blocks the card's limit at purchase.
public struct EMIPlan: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var cardID: UUID
    public var purchasePrice: Money
    public var instalmentAmount: Money
    public var count: Int
    public var firstDay: Day
    public var purchaseDay: Day
    public var createdAt: Date
    public var categoryID: UUID?
    public var note: String
    public var choice: InclusionChoice?
    public var isImported: Bool

    public init(id: UUID = UUID(), cardID: UUID, purchasePrice: Money, instalmentAmount: Money, count: Int, firstDay: Day,
                purchaseDay: Day, createdAt: Date, categoryID: UUID? = nil, note: String = "",
                choice: InclusionChoice? = nil, isImported: Bool = false) {
        self.id = id
        self.cardID = cardID
        self.purchasePrice = purchasePrice
        self.instalmentAmount = instalmentAmount
        self.count = max(1, count)
        self.firstDay = firstDay
        self.purchaseDay = purchaseDay
        self.createdAt = createdAt
        self.categoryID = categoryID
        self.note = note
        self.choice = choice
        self.isImported = isImported
    }

    /// Takes the place of `purchase`. Its date and inclusion carry over, so the limit used does not move.
    public init(converting purchase: LedgerEntry, instalmentAmount: Money, count: Int, firstDay: Day) {
        self.init(cardID: purchase.accountID, purchasePrice: purchase.amount, instalmentAmount: instalmentAmount,
                  count: count, firstDay: firstDay, purchaseDay: purchase.day, createdAt: purchase.createdAt,
                  categoryID: purchase.categoryID, note: purchase.note, choice: purchase.fromChoice,
                  isImported: purchase.isImported)
    }

    /// Interest is spread evenly. The last instalment takes any rounding left over.
    public var instalments: [Instalment] {
        let total = instalmentAmount * count
        let interest = max(.zero, total - purchasePrice)
        let shortfall = max(.zero, purchasePrice - total)
        let share = Money(paise: interest.paise / Int64(count))
        return (1...count).map { number in
            let isLast = number == count
            return Instalment(number: number, day: firstDay.adding(months: number - 1),
                              amount: isLast ? instalmentAmount + shortfall : instalmentAmount,
                              interest: isLast ? interest - share * (count - 1) : share)
        }
    }

    /// Instalments due by `day` that have no entry yet. IDs are fixed per instalment, so posting twice can't duplicate.
    public func missingEntries(posted: [LedgerEntry], through day: Day) -> [LedgerEntry] {
        let done = Set(posted.compactMap { $0.emi?.planID == id ? $0.emi?.number : nil })
        return instalments.filter { $0.day <= day && !done.contains($0.number) }.map { instalment in
            LedgerEntry(id: entryID(instalment.number), kind: .expense, day: instalment.day, createdAt: createdAt,
                        amount: instalment.amount, accountID: cardID, categoryID: categoryID, note: note,
                        emi: EMILink(planID: id, number: instalment.number))
        }
    }

    private func entryID(_ number: Int) -> UUID {
        let hash = Array(SHA256.hash(data: Data("\(id.uuidString)#\(number)".utf8)))
        return UUID(uuid: (hash[0], hash[1], hash[2], hash[3], hash[4], hash[5], hash[6] & 0x0F | 0x80, hash[7],
                           hash[8] & 0x3F | 0x80, hash[9], hash[10], hash[11], hash[12], hash[13], hash[14], hash[15]))
    }
}

/// Everything the money rules need, read at one moment.
public struct Ledger: Sendable {
    public let accounts: [Account]
    public let groups: [LimitGroup]
    public let entries: [LedgerEntry]
    public let plans: [EMIPlan]
    public let checkpoints: [Checkpoint]
    let accountsByID: [UUID: Account]
    let plansByID: [UUID: EMIPlan]
    let latest: [Checkpoint.Target: Checkpoint]

    public init(accounts: [Account], groups: [LimitGroup] = [], entries: [LedgerEntry] = [],
                checkpoints: [Checkpoint] = [], plans: [EMIPlan] = []) {
        self.accounts = accounts
        self.groups = groups
        self.entries = entries
        self.plans = plans
        self.checkpoints = checkpoints
        accountsByID = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        plansByID = Dictionary(plans.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        latest = Dictionary(checkpoints.map { ($0.target, $0) }, uniquingKeysWith: { $0.at >= $1.at ? $0 : $1 })
    }

    public func account(_ id: UUID?) -> Account? { id.flatMap { accountsByID[$0] } }

    /// The same ledger with this entry added or changed, to show its effect before saving.
    public func adding(_ entry: LedgerEntry) -> Ledger {
        Ledger(accounts: accounts, groups: groups, entries: entries.filter { $0.id != entry.id } + [entry], checkpoints: checkpoints, plans: plans)
    }
}
