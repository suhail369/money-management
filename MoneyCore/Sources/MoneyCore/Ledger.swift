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
        case .prepaid: "UPI wallet"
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
    /// No longer used, so left out everywhere: Home, the lists to choose from and the totals.
    public var isHidden: Bool
    /// Only its card on Home is left out. It still counts in the totals.
    public var isOffHome: Bool
    /// A card's own limit. Unused when the card belongs to a limit group.
    public var creditLimit: Money
    public var limitGroupID: UUID?
    /// When a card's bills come and are due. Nil until the user enters them.
    public var billDays: BillDays?

    public init(id: UUID = UUID(), name: String, group: AccountGroup, owner: Owner = .mine, isHidden: Bool = false, isOffHome: Bool = false,
                creditLimit: Money = .zero, limitGroupID: UUID? = nil, billDays: BillDays? = nil) {
        self.id = id
        self.name = name
        self.group = group
        self.owner = owner
        self.isHidden = isHidden
        self.isOffHome = isOffHome
        self.creditLimit = creditLimit
        self.limitGroupID = limitGroupID
        self.billDays = billDays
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

    /// A name for the limit of these cards, such as `City cards` for "City Red Card" and "City Blue Card".
    public static func name(for cards: [String]) -> String {
        guard let first = cards.first, cards.count > 1 else { return cards.first ?? "" }
        let words = cards.map { $0.split(separator: " ").map(String.init) }
        let common = words[0].indices.prefix { place in
            words.allSatisfy { $0.indices.contains(place) && $0[place].caseInsensitiveCompare(words[0][place]) == .orderedSame }
        }.map { words[0][$0] }
        let start = withoutCard(common)
        if !start.isEmpty { return "\(start) cards" }
        guard cards.count == 2 else { return "\(first) and \(cards.count - 1) more" }
        let short = words.map(withoutCard)
        // Said on neither, it is short enough for Home.
        return zip(short, cards).allSatisfy { !$0.isEmpty && $0 != $1 } ? "\(short[0]) and \(short[1])" : "\(first) and \(cards[1])"
    }

    /// True for names that start with the same word, such as the bank's.
    public static func areSimilar(_ a: String, _ b: String) -> Bool {
        guard let bank = a.split(separator: " ").first else { return false }
        return b.split(separator: " ").first?.caseInsensitiveCompare(bank) == .orderedSame
    }

    private static func withoutCard(_ words: [String]) -> String {
        let said: Set = ["card", "cards", "credit"]
        return words.prefix((words.lastIndex { !said.contains($0.lowercased()) } ?? -1) + 1).joined(separator: " ")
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

public struct LedgerEntry: Identifiable, Hashable, Sendable {
    public enum Side: Hashable, Sendable { case from, to }

    public static let mostPhotos = 3

    public var id: UUID
    public var kind: EntryKind
    public var day: Day
    public var createdAt: Date
    public var amount: Money
    /// Only transfers have a fee. It is paid from `accountID`.
    public var fee: Money
    /// Set when it was paid in another currency. `amount` is what that was in rupees.
    public var original: ForeignAmount?
    public var accountID: UUID
    /// Where a transfer goes, or the loan an expense pays off.
    public var toAccountID: UUID?
    public var categoryID: UUID?
    public var note: String
    /// Longer text kept with the entry. Never suggested.
    public var details: String
    /// The pictures themselves are kept apart, so entries stay small.
    public var photoIDs: [UUID]
    public var fromChoice: InclusionChoice?
    public var toChoice: InclusionChoice?
    public var emi: EMILink?
    /// The repeat that added it by itself. Nil when the user added it.
    public var repeatID: UUID?
    public var isImported: Bool

    public init(id: UUID = UUID(), kind: EntryKind, day: Day, createdAt: Date, amount: Money, fee: Money = .zero,
                original: ForeignAmount? = nil, accountID: UUID, toAccountID: UUID? = nil, categoryID: UUID? = nil, note: String = "", details: String = "",
                photoIDs: [UUID] = [], fromChoice: InclusionChoice? = nil, toChoice: InclusionChoice? = nil, emi: EMILink? = nil,
                repeatID: UUID? = nil, isImported: Bool = false) {
        self.id = id
        self.kind = kind
        self.day = day
        self.createdAt = createdAt
        self.amount = amount
        self.fee = fee
        self.original = original
        self.accountID = accountID
        self.toAccountID = toAccountID
        self.categoryID = categoryID
        self.note = note
        self.details = details
        self.photoIDs = photoIDs
        self.fromChoice = fromChoice
        self.toChoice = toChoice
        self.emi = emi
        self.repeatID = repeatID
        self.isImported = isImported
    }
}

/// Everything the money rules need, read at one moment.
public struct Ledger: Sendable {
    public let accounts: [Account]
    public let groups: [LimitGroup]
    public let entries: [LedgerEntry]
    public let plans: [EMIPlan]
    public let checkpoints: [Checkpoint]
    public let billAnswers: [BillAnswer]
    public let repeats: [RepeatRule]
    public let loans: [Loan]
    /// The entries, and the day each thing was bought on EMI.
    public let activity: [LedgerEntry]
    let accountsByID: [UUID: Account]
    let plansByID: [UUID: EMIPlan]
    let loansByID: [UUID: Loan]
    let latest: [Checkpoint.Target: Checkpoint]
    let posted: Set<EMILink>

    public init(accounts: [Account], groups: [LimitGroup] = [], entries: [LedgerEntry] = [],
                checkpoints: [Checkpoint] = [], plans: [EMIPlan] = [], billAnswers: [BillAnswer] = [], repeats: [RepeatRule] = [],
                loans: [Loan] = []) {
        self.accounts = accounts
        self.groups = groups
        self.entries = entries
        self.plans = plans
        self.checkpoints = checkpoints
        self.billAnswers = billAnswers
        self.repeats = repeats
        self.loans = loans
        activity = entries + plans.map(\.purchase)
        accountsByID = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        plansByID = Dictionary(plans.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        loansByID = Dictionary(loans.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        posted = Set(entries.compactMap(\.emi))
        latest = Dictionary(checkpoints.map { ($0.target, $0) }, uniquingKeysWith: { $0.at >= $1.at ? $0 : $1 })
    }

    public func account(_ id: UUID?) -> Account? { id.flatMap { accountsByID[$0] } }

    public func plan(_ id: UUID?) -> EMIPlan? { id.flatMap { plansByID[$0] } }

    /// The same ledger with this entry added or changed, to show its effect before saving.
    public func adding(_ entry: LedgerEntry) -> Ledger { replacing(entry.id, entries: [entry]) }

    /// The same with something bought on EMI, and its instalments up to `day`.
    public func adding(_ plan: EMIPlan, on day: Day) -> Ledger { replacing(plan.id, entries: plan.missingEntries(posted: [], through: day), plans: [plan]) }

    /// A purchase and its EMI plan have the same ID, so one takes the place of the other.
    private func replacing(_ id: UUID, entries new: [LedgerEntry], plans newPlans: [EMIPlan] = []) -> Ledger {
        Ledger(accounts: accounts, groups: groups, entries: entries.filter { $0.id != id && $0.emi?.planID != id } + new, checkpoints: checkpoints,
               plans: plans.filter { $0.id != id } + newPlans, billAnswers: billAnswers, repeats: repeats, loans: loans)
    }
}
