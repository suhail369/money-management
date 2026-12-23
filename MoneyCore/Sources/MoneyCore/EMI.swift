import CryptoKit
import Foundation

public struct EMILink: Hashable, Codable, Sendable {
    public var planID: UUID
    /// 1 for the first instalment, 0 for the purchase itself.
    public var number: Int

    public init(planID: UUID, number: Int) {
        self.planID = planID
        self.number = number
    }
}

extension LedgerEntry {
    /// The day something was bought on EMI, at its full price. Made from its plan, never stored, and never spending.
    public var isEMIPurchase: Bool { emi?.number == 0 }
    public var isInstalment: Bool { emi != nil && !isEMIPurchase }
}

/// How a purchase is paid off, as chosen on the add screen.
public struct EMITerms: Hashable, Sendable {
    /// Months. Zero until it is chosen.
    public var count: Int
    /// Nil splits the price evenly.
    public var instalment: Money?
    /// Nil is a month after buying.
    public var firstDay: Day?

    public init(count: Int = 0, instalment: Money? = nil, firstDay: Day? = nil) {
        self.count = count
        self.instalment = instalment
        self.firstDay = firstDay
    }

    /// What each month costs without interest. The last month takes the paise left over.
    public static func evenly(_ price: Money, over count: Int) -> Money { Money(paise: price.paise / Int64(max(1, count))) }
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
    public static let maxCount = 120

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
    public var details: String
    public var photoIDs: [UUID]
    public var choice: InclusionChoice?
    public var isImported: Bool
    /// Instalments the user deleted, so they aren't added again.
    public var skipped: Set<Int> = []

    public init(id: UUID = UUID(), cardID: UUID, purchasePrice: Money, instalmentAmount: Money, count: Int, firstDay: Day,
                purchaseDay: Day, createdAt: Date, categoryID: UUID? = nil, note: String = "", details: String = "",
                photoIDs: [UUID] = [], choice: InclusionChoice? = nil, isImported: Bool = false) {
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
        self.details = details
        self.photoIDs = photoIDs
        self.choice = choice
        self.isImported = isImported
    }

    /// Takes the place of `purchase`. Its ID, date and inclusion carry over, so the limit used does not move.
    public init(buying purchase: LedgerEntry, terms: EMITerms) {
        self.init(id: purchase.id, cardID: purchase.accountID, purchasePrice: purchase.amount,
                  instalmentAmount: terms.instalment ?? EMITerms.evenly(purchase.amount, over: terms.count), count: terms.count,
                  firstDay: terms.firstDay ?? purchase.day.adding(months: 1), purchaseDay: purchase.day, createdAt: purchase.createdAt,
                  categoryID: purchase.categoryID, note: purchase.note, details: purchase.details, photoIDs: purchase.photoIDs, choice: purchase.fromChoice,
                  isImported: purchase.isImported)
    }

    public var terms: EMITerms {
        EMITerms(count: count, instalment: instalmentAmount == EMITerms.evenly(purchasePrice, over: count) ? nil : instalmentAmount,
                 firstDay: firstDay == purchaseDay.adding(months: 1) ? nil : firstDay)
    }

    public var purchase: LedgerEntry {
        LedgerEntry(id: id, kind: .expense, day: purchaseDay, createdAt: createdAt, amount: purchasePrice, accountID: cardID, categoryID: categoryID,
                    note: note, details: details, photoIDs: photoIDs, fromChoice: choice, emi: EMILink(planID: id, number: 0), isImported: isImported)
    }

    /// All of it together.
    public var interest: Money { instalments.map(\.interest).sum() }

    public func instalments(after day: Day) -> [Instalment] { instalments.filter { $0.day > day } }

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
        return instalments.filter { $0.day <= day && !done.contains($0.number) && !skipped.contains($0.number) }.map { instalment in
            LedgerEntry(id: entryID(instalment.number), kind: .expense, day: instalment.day, createdAt: createdAt,
                        amount: instalment.amount, accountID: cardID, categoryID: categoryID, note: note, details: details,
                        emi: EMILink(planID: id, number: instalment.number))
        }
    }

    func entryID(_ number: Int) -> UUID { UUID(hashing: "\(id.uuidString)#\(number)") }
}

extension UUID {
    /// The same ID for the same text, every time.
    init(hashing text: String) {
        let hash = Array(SHA256.hash(data: Data(text.utf8)))
        self.init(uuid: (hash[0], hash[1], hash[2], hash[3], hash[4], hash[5], hash[6] & 0x0F | 0x80, hash[7],
                         hash[8] & 0x3F | 0x80, hash[9], hash[10], hash[11], hash[12], hash[13], hash[14], hash[15]))
    }
}
