import Foundation
import MoneyCore
import SwiftData

// Shaped for iCloud: every field has a default, nothing is unique, and records point to each other by ID.
// Amounts are whole paise. Days are stored as numbers such as 20261223, so they sort and never shift time zone.

@Model final class AccountRecord {
    var id = UUID()
    var name = ""
    var group = AccountGroup.bank.rawValue
    var owner = Owner.mine.rawValue
    var isHidden = false
    var isOffHome = false
    var order = 0
    var creditLimit: Int64 = 0
    var limitGroupID: UUID?
    /// Days of the month, or 0 when the user hasn't entered them.
    var statementDay = 0
    var dueDay = 0
    var billsSince = 0

    init(_ account: Account, order: Int) {
        id = account.id
        self.order = order
        update(account)
    }

    /// Everything the account form edits. Sharing a limit is changed only through the limit group.
    func update(_ account: Account) {
        name = account.name
        group = account.group.rawValue
        owner = account.owner.rawValue
        isHidden = account.isHidden
        isOffHome = account.isOffHome
        creditLimit = account.creditLimit.paise
        set(account.billDays)
    }

    func set(_ days: BillDays?) { (statementDay, dueDay, billsSince) = (days?.statement ?? 0, days?.due ?? 0, days?.since.stored ?? 0) }

    var value: Account {
        Account(id: id, name: name, group: AccountGroup(rawValue: group) ?? .other, owner: Owner(rawValue: owner) ?? .mine,
                isHidden: isHidden, isOffHome: isOffHome, creditLimit: Money(paise: creditLimit), limitGroupID: limitGroupID,
                billDays: statementDay > 0 && dueDay > 0 ? BillDays(statement: statementDay, due: dueDay, since: Day(stored: billsSince)) : nil)
    }
}

@Model final class LimitGroupRecord {
    var id = UUID()
    var name = ""
    var limit: Int64 = 0

    init(_ group: LimitGroup) {
        id = group.id
        name = group.name
        limit = group.limit.paise
    }

    var value: LimitGroup { LimitGroup(id: id, name: name, limit: Money(paise: limit)) }
}

@Model final class CheckpointRecord {
    var id = UUID()
    var kind = ""
    var targetID = UUID()
    var day = 0
    var at = Date(timeIntervalSince1970: 0)
    var amount: Int64 = 0
    /// How far the app's own figure was off, or nil the first time.
    var correction: Int64?

    init(_ checkpoint: Checkpoint) {
        id = checkpoint.id
        (kind, targetID) = checkpoint.target.stored
        day = checkpoint.day.stored
        at = checkpoint.at
        amount = checkpoint.amount.paise
    }

    var value: Checkpoint? {
        guard let target = Checkpoint.Target(kind: kind, id: targetID) else { return nil }
        return Checkpoint(id: id, target: target, day: Day(stored: day), at: at, amount: Money(paise: amount))
    }
}

@Model final class EntryRecord {
    var id = UUID()
    var kind = EntryKind.expense.rawValue
    var day = 0
    var createdAt = Date(timeIntervalSince1970: 0)
    var amount: Int64 = 0
    var fee: Int64 = 0
    /// In thousandths. Zero when it was paid in rupees.
    var originalAmount: Int64 = 0
    var originalCurrency = ""
    var accountID = UUID()
    var toAccountID: UUID?
    var categoryID: UUID?
    var note = ""
    var details = ""
    /// IDs of its pictures, one after the other.
    var photos = ""
    var fromCheckpointID: UUID?
    var isInFromFigure = false
    var toCheckpointID: UUID?
    var isInToFigure = false
    var emiPlanID: UUID?
    var emiNumber = 0
    var repeatID: UUID?
    var isImported = false

    init(_ entry: LedgerEntry) {
        id = entry.id
        update(entry)
    }

    func update(_ entry: LedgerEntry) {
        kind = entry.kind.rawValue
        day = entry.day.stored
        createdAt = entry.createdAt
        amount = entry.amount.paise
        fee = entry.fee.paise
        (originalAmount, originalCurrency) = (entry.original?.thousandths ?? 0, entry.original?.code ?? "")
        accountID = entry.accountID
        toAccountID = entry.toAccountID
        categoryID = entry.categoryID
        note = entry.note
        details = entry.details
        photos = PhotoRecord.text(of: entry.photoIDs)
        emiPlanID = entry.emi?.planID
        emiNumber = entry.emi?.number ?? 0
        repeatID = entry.repeatID
        isImported = entry.isImported
        set(entry.fromChoice, side: .from)
        set(entry.toChoice, side: .to)
    }

    func set(_ choice: InclusionChoice?, side: LedgerEntry.Side) {
        switch side {
        case .from: (fromCheckpointID, isInFromFigure) = (choice?.checkpointID, choice?.isIncluded ?? false)
        case .to: (toCheckpointID, isInToFigure) = (choice?.checkpointID, choice?.isIncluded ?? false)
        }
    }

    var value: LedgerEntry {
        LedgerEntry(id: id, kind: EntryKind(rawValue: kind) ?? .expense, day: Day(stored: day), createdAt: createdAt,
                    amount: Money(paise: amount), fee: Money(paise: fee), original: ForeignAmount(thousandths: originalAmount, code: originalCurrency),
                    accountID: accountID, toAccountID: toAccountID, categoryID: categoryID, note: note, details: details,
                    photoIDs: PhotoRecord.ids(in: photos), fromChoice: fromCheckpointID.map { InclusionChoice(checkpointID: $0, isIncluded: isInFromFigure) },
                    toChoice: toCheckpointID.map { InclusionChoice(checkpointID: $0, isIncluded: isInToFigure) },
                    emi: emiPlanID.map { EMILink(planID: $0, number: emiNumber) }, repeatID: repeatID, isImported: isImported)
    }
}

/// Something bought on EMI. Its instalments are entries, added when they are due.
@Model final class EMIPlanRecord {
    var id = UUID()
    var cardID = UUID()
    var price: Int64 = 0
    var instalment: Int64 = 0
    var count = 1
    var firstDay = 0
    var purchaseDay = 0
    var createdAt = Date(timeIntervalSince1970: 0)
    var categoryID: UUID?
    var note = ""
    var details = ""
    var photos = ""
    var checkpointID: UUID?
    var isInFigure = false
    var isImported = false
    /// Numbers of the instalments that were deleted, such as `2,5`.
    var skipped = ""

    init(_ plan: EMIPlan) {
        id = plan.id
        update(plan)
    }

    func update(_ plan: EMIPlan) {
        cardID = plan.cardID
        price = plan.purchasePrice.paise
        instalment = plan.instalmentAmount.paise
        count = plan.count
        firstDay = plan.firstDay.stored
        purchaseDay = plan.purchaseDay.stored
        createdAt = plan.createdAt
        categoryID = plan.categoryID
        note = plan.note
        details = plan.details
        photos = PhotoRecord.text(of: plan.photoIDs)
        isImported = plan.isImported
        skipped = plan.skipped.sorted().map(String.init).joined(separator: ",")
        set(plan.choice)
    }

    func set(_ choice: InclusionChoice?) { (checkpointID, isInFigure) = (choice?.checkpointID, choice?.isIncluded ?? false) }

    var value: EMIPlan {
        var plan = EMIPlan(id: id, cardID: cardID, purchasePrice: Money(paise: price), instalmentAmount: Money(paise: instalment), count: count,
                firstDay: Day(stored: firstDay), purchaseDay: Day(stored: purchaseDay), createdAt: createdAt, categoryID: categoryID, note: note,
                details: details, photoIDs: PhotoRecord.ids(in: photos), choice: checkpointID.map { InclusionChoice(checkpointID: $0, isIncluded: isInFigure) }, isImported: isImported)
        plan.skipped = Set(skipped.split(separator: ",").compactMap { Int($0) })
        return plan
    }
}

/// An entry that is added again by itself.
@Model final class RepeatRecord {
    var id = UUID()
    var createdAt = Date(timeIntervalSince1970: 0)
    var frequency = Frequency.monthly.rawValue
    var start = 0
    var doneThrough = 0
    var kind = EntryKind.expense.rawValue
    var amount: Int64 = 0
    var fee: Int64 = 0
    var accountID = UUID()
    var toAccountID: UUID?
    var categoryID: UUID?
    var note = ""
    var details = ""

    init(_ rule: RepeatRule) {
        id = rule.id
        update(rule)
    }

    func update(_ rule: RepeatRule) {
        createdAt = rule.createdAt
        frequency = rule.frequency.rawValue
        start = rule.start.stored
        doneThrough = rule.doneThrough.stored
        kind = rule.entry.kind.rawValue
        amount = rule.entry.amount.paise
        fee = rule.entry.fee.paise
        accountID = rule.entry.accountID
        toAccountID = rule.entry.toAccountID
        categoryID = rule.entry.categoryID
        note = rule.entry.note
        details = rule.entry.details
    }

    /// Nil for a frequency of a newer version, which must not turn into another one.
    var value: RepeatRule? {
        guard let frequency = Frequency(rawValue: frequency), let kind = EntryKind(rawValue: kind) else { return nil }
        let entry = EntryTemplate(kind: kind, amount: Money(paise: amount), fee: Money(paise: fee), accountID: accountID, toAccountID: toAccountID,
                                  categoryID: categoryID, note: note, details: details)
        return RepeatRule(id: id, createdAt: createdAt, entry: entry, frequency: frequency, start: Day(stored: start), doneThrough: Day(stored: doneThrough))
    }
}

/// Something the user starred, to add it again.
@Model final class StarRecord {
    var id = UUID()
    var addedAt = Date(timeIntervalSince1970: 0)
    var kind = EntryKind.expense.rawValue
    var amount: Int64 = 0
    var fee: Int64 = 0
    var accountID = UUID()
    var toAccountID: UUID?
    var categoryID: UUID?
    var note = ""
    var details = ""

    init(_ star: Star) {
        id = star.id
        addedAt = star.addedAt
        kind = star.entry.kind.rawValue
        amount = star.entry.amount.paise
        fee = star.entry.fee.paise
        accountID = star.entry.accountID
        toAccountID = star.entry.toAccountID
        categoryID = star.entry.categoryID
        note = star.entry.note
        details = star.entry.details
    }

    var value: Star {
        Star(id: id, addedAt: addedAt, entry: EntryTemplate(kind: EntryKind(rawValue: kind) ?? .expense, amount: Money(paise: amount), fee: Money(paise: fee),
                                                            accountID: accountID, toAccountID: toAccountID, categoryID: categoryID, note: note, details: details))
    }
}

@Model final class CategoryRecord {
    var id = UUID()
    var name = ""
    var emoji = ""
    var kind = CategoryKind.expense.rawValue
    var parentID: UUID?
    var order = 0
    var breaksStreak = true

    init(_ category: MoneyCategory, order: Int) {
        id = category.id
        self.order = order
        update(category)
    }

    func update(_ category: MoneyCategory) {
        name = category.name
        emoji = category.emoji
        kind = category.kind.rawValue
        parentID = category.parentID
        breaksStreak = category.breaksStreak
    }

    var value: MoneyCategory {
        MoneyCategory(id: id, name: name, emoji: emoji, kind: CategoryKind(rawValue: kind) ?? .expense, parentID: parentID, breaksStreak: breaksStreak)
    }
}

/// One budget per category and month, or per month for the total.
@Model final class BudgetRecord {
    var id = UUID()
    /// Nil for the total.
    var categoryID: UUID?
    /// A number such as 202612.
    var month = 0
    var amount: Int64 = 0

    init(_ budget: Budget) {
        categoryID = budget.categoryID
        month = budget.from.stored
        amount = budget.amount.paise
    }

    var value: Budget { Budget(categoryID, from: Month(stored: month), amount: Money(paise: amount)) }
}

/// What the user said about one bill of a card.
@Model final class BillRecord {
    var id = UUID()
    var cardID = UUID()
    /// The month of the statement, a number such as 202612.
    var month = 0
    /// Nil uses what the app works out.
    var amount: Int64?
    var dueDay: Int?
    var isPaid = false

    init(_ answer: BillAnswer) {
        id = answer.id
        cardID = answer.cardID
        month = answer.month.stored
        update(answer)
    }

    func update(_ answer: BillAnswer) { (amount, dueDay, isPaid) = (answer.amount?.paise, answer.dueDay?.stored, answer.isPaid) }

    var value: BillAnswer {
        BillAnswer(cardID: cardID, month: Month(stored: month), amount: amount.map { Money(paise: $0) }, dueDay: dueDay.map { Day(stored: $0) }, isPaid: isPaid)
    }
}

/// A day the user said nothing avoidable was spent on.
@Model final class NoSpendRecord {
    var id = UUID()
    var day = 0

    init(_ day: Day) { self.day = day.stored }
}

/// A streak reward that was celebrated.
@Model final class RewardRecord {
    var id = UUID()
    var days = 0
    /// First day of the streak it was celebrated in, so the next streak can earn it again.
    var streakStart = 0

    init(days: Int, streakStart: Day) {
        self.days = days
        self.streakStart = streakStart.stored
    }
}

extension Month {
    var stored: Int { year * 100 + month }
    init(stored: Int) { self.init(stored / 100, stored % 100) }
}

extension Day {
    var stored: Int { year * 10_000 + month * 100 + day }
    init(stored: Int) { self.init(stored / 10_000, stored / 100 % 100, stored % 100) }
}

extension Checkpoint.Target {
    var stored: (kind: String, id: UUID) {
        switch self {
        case .account(let id): ("account", id)
        case .limitGroup(let id): ("limitGroup", id)
        case .cardOwed(let id): ("cardOwed", id)
        }
    }

    init?(kind: String, id: UUID) {
        switch kind {
        case "account": self = .account(id)
        case "limitGroup": self = .limitGroup(id)
        case "cardOwed": self = .cardOwed(id)
        default: return nil
        }
    }
}

/// A picture, apart from the entry it belongs to. iCloud sync can use the same table later.
@Model final class PhotoRecord {
    var id = UUID()
    var addedAt = Date(timeIntervalSince1970: 0)
    /// Large ones become files next to the database, and are read only when they are asked for.
    @Attribute(.externalStorage) var picture: Data?

    init(id: UUID, addedAt: Date, picture: Data) { (self.id, self.addedAt, self.picture) = (id, addedAt, picture) }

    static func text(of ids: [UUID]) -> String { ids.map(\.uuidString).joined(separator: ",") }

    static func ids(in text: String) -> [UUID] { text.isEmpty ? [] : text.split(separator: ",").compactMap { UUID(uuidString: String($0)) } }
}
