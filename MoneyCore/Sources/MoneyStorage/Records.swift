import Foundation
import MoneyCore
import SwiftData

// Shaped for iCloud: every field has a default, nothing is unique, and records point to each other by ID.
// Amounts are whole paise. Days are stored as numbers such as 20261223, so they sort and never shift time zone.

/// A record that holds one value of the state.
protocol StoredRecord: PersistentModel {
    associatedtype Value: Equatable
    associatedtype Key: Hashable

    init(_ value: Value)
    func update(_ value: Value)
    /// What makes it the same thing, even when everything else changed.
    var key: Key { get }
    static func key(of value: Value) -> Key
    static func matching(_ key: Key) -> Predicate<Self>
}

/// One whose place the user chooses.
protocol OrderedRecord: StoredRecord {
    var id: UUID { get }
    var order: Int { get set }
}

extension StoredRecord where Value: Identifiable, Key == Value.ID {
    static func key(of value: Value) -> Key { value.id }
}

@Model final class AccountRecord: OrderedRecord {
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

    init(_ account: Account) {
        id = account.id
        update(account)
    }

    var key: UUID { id }
    static func matching(_ id: UUID) -> Predicate<AccountRecord> { #Predicate { $0.id == id } }

    func update(_ account: Account) {
        name = account.name
        group = account.group.rawValue
        owner = account.owner.rawValue
        isHidden = account.isHidden
        isOffHome = account.isOffHome
        creditLimit = account.creditLimit.paise
        limitGroupID = account.limitGroupID
        (statementDay, dueDay, billsSince) = (account.billDays?.statement ?? 0, account.billDays?.due ?? 0, account.billDays?.since.stored ?? 0)
    }

    var value: Account {
        Account(id: id, name: name, group: AccountGroup(rawValue: group) ?? .other, owner: Owner(rawValue: owner) ?? .mine,
                isHidden: isHidden, isOffHome: isOffHome, creditLimit: Money(paise: creditLimit), limitGroupID: limitGroupID,
                billDays: statementDay > 0 && dueDay > 0 ? BillDays(statement: statementDay, due: dueDay, since: Day(stored: billsSince)) : nil)
    }
}

@Model final class LimitGroupRecord: StoredRecord {
    var id = UUID()
    var name = ""
    var limit: Int64 = 0

    init(_ group: LimitGroup) {
        id = group.id
        update(group)
    }

    var key: UUID { id }
    static func matching(_ id: UUID) -> Predicate<LimitGroupRecord> { #Predicate { $0.id == id } }

    func update(_ group: LimitGroup) { (name, limit) = (group.name, group.limit.paise) }

    var value: LimitGroup { LimitGroup(id: id, name: name, limit: Money(paise: limit)) }
}

@Model final class CheckpointRecord: StoredRecord {
    var id = UUID()
    var kind = ""
    var targetID = UUID()
    var day = 0
    var at = Date(timeIntervalSince1970: 0)
    var amount: Int64 = 0
    /// How far the app's own figure was off, or nil the first time.
    var correction: Int64?

    init(_ figure: Confirmation) {
        id = figure.id
        update(figure)
    }

    var key: UUID { id }
    static func matching(_ id: UUID) -> Predicate<CheckpointRecord> { #Predicate { $0.id == id } }

    func update(_ figure: Confirmation) {
        (kind, targetID) = figure.checkpoint.target.stored
        day = figure.checkpoint.day.stored
        at = figure.checkpoint.at
        amount = figure.checkpoint.amount.paise
        correction = figure.correction?.paise
    }

    /// Nil for a kind of a newer version.
    var value: Confirmation? {
        guard let target = Checkpoint.Target(kind: kind, id: targetID) else { return nil }
        return Confirmation(checkpoint: Checkpoint(id: id, target: target, day: Day(stored: day), at: at, amount: Money(paise: amount)), correction: correction.map { Money(paise: $0) })
    }
}

@Model final class EntryRecord: StoredRecord {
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

    var key: UUID { id }
    static func matching(_ id: UUID) -> Predicate<EntryRecord> { #Predicate { $0.id == id } }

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
        (fromCheckpointID, isInFromFigure) = (entry.fromChoice?.checkpointID, entry.fromChoice?.isIncluded ?? false)
        (toCheckpointID, isInToFigure) = (entry.toChoice?.checkpointID, entry.toChoice?.isIncluded ?? false)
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
@Model final class EMIPlanRecord: StoredRecord {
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

    var key: UUID { id }
    static func matching(_ id: UUID) -> Predicate<EMIPlanRecord> { #Predicate { $0.id == id } }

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
        (checkpointID, isInFigure) = (plan.choice?.checkpointID, plan.choice?.isIncluded ?? false)
    }

    var value: EMIPlan {
        var plan = EMIPlan(id: id, cardID: cardID, purchasePrice: Money(paise: price), instalmentAmount: Money(paise: instalment), count: count,
                firstDay: Day(stored: firstDay), purchaseDay: Day(stored: purchaseDay), createdAt: createdAt, categoryID: categoryID, note: note,
                details: details, photoIDs: PhotoRecord.ids(in: photos), choice: checkpointID.map { InclusionChoice(checkpointID: $0, isIncluded: isInFigure) }, isImported: isImported)
        plan.skipped = Set(skipped.split(separator: ",").compactMap { Int($0) })
        return plan
    }
}

/// An entry that is added again by itself.
@Model final class RepeatRecord: StoredRecord {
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
    /// Only for a subscription, or else 0. The last two only with a discount.
    var since = 0
    var fullPrice: Int64 = 0
    var fullPriceFrom = 0
    var email = ""
    var notes = ""
    /// Or 0 while it goes on.
    var lastDay = 0

    init(_ rule: RepeatRule) {
        id = rule.id
        update(rule)
    }

    var key: UUID { id }
    static func matching(_ id: UUID) -> Predicate<RepeatRecord> { #Predicate { $0.id == id } }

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
        let discount = rule.subscription?.discount
        since = rule.subscription?.since.stored ?? 0
        fullPrice = discount?.fullPrice.paise ?? 0
        fullPriceFrom = discount?.from.stored ?? 0
        (email, notes) = (rule.subscription?.email ?? "", rule.subscription?.notes ?? "")
        lastDay = rule.last?.stored ?? 0
    }

    /// Nil for a frequency of a newer version, which must not turn into another one.
    var value: RepeatRule? {
        guard let frequency = Frequency(rawValue: frequency), let kind = EntryKind(rawValue: kind) else { return nil }
        let entry = EntryTemplate(kind: kind, amount: Money(paise: amount), fee: Money(paise: fee), accountID: accountID, toAccountID: toAccountID,
                                  categoryID: categoryID, note: note, details: details)
        let discount = fullPriceFrom == 0 ? nil : Subscription.Discount(fullPrice: Money(paise: fullPrice), from: Day(stored: fullPriceFrom))
        return RepeatRule(id: id, createdAt: createdAt, entry: entry, frequency: frequency, start: Day(stored: start), doneThrough: Day(stored: doneThrough),
                          subscription: since == 0 ? nil : Subscription(since: Day(stored: since), discount: discount, email: email, notes: notes),
                          last: lastDay == 0 ? nil : Day(stored: lastDay))
    }
}

/// The details of a loan account.
@Model final class LoanRecord: StoredRecord {
    /// That of its account.
    var id = UUID()
    var sanctioned: Int64?
    var disbursed: Int64 = 0
    /// Such as `20230101:850,20270201:875`: the day and the rate in hundredths of a percent.
    var rates = ""
    var emi: Int64 = 0
    var emiDay = 1
    /// Days, or 0 when they aren't known.
    var firstEMI = 0
    var bankMonths: Int?
    var bankMonthsOn = 0
    var answeredCheckpointID: UUID?
    var hasInterest = false
    /// Such as `20230105:payment:2500000,20230131:interest:1700000:1`: the day, the kind, the paise, and a 1 when it was worked out.
    var history = ""

    init(_ loan: Loan) {
        id = loan.id
        update(loan)
    }

    var key: UUID { id }
    static func matching(_ id: UUID) -> Predicate<LoanRecord> { #Predicate { $0.id == id } }

    func update(_ loan: Loan) {
        (sanctioned, disbursed, emi, emiDay) = (loan.sanctioned?.paise, loan.disbursed.paise, loan.emi.paise, loan.emiDay)
        rates = loan.rates.map { "\($0.from.stored):\($0.hundredths)" }.joined(separator: ",")
        history = loan.history.map { "\($0.day.stored):\($0.kind.rawValue):\($0.amount.paise)\($0.isWorkedOut ? ":1" : "")" }.joined(separator: ",")
        (firstEMI, bankMonths, bankMonthsOn) = (loan.firstEMI?.stored ?? 0, loan.bankMonths, loan.bankMonthsOn?.stored ?? 0)
        (answeredCheckpointID, hasInterest) = (loan.interestAnswer?.checkpointID, loan.interestAnswer?.isIncluded ?? false)
    }

    /// Nil without a rate that can be read, because then no interest would be added.
    var value: Loan? {
        let rates = rates.split(separator: ",").compactMap { rate -> LoanRate? in
            let parts = rate.split(separator: ":").compactMap { Int($0) }
            return parts.count == 2 ? LoanRate(from: Day(stored: parts[0]), hundredths: parts[1]) : nil
        }
        guard !rates.isEmpty else { return nil }
        let history = history.split(separator: ",").compactMap { line -> LoanLine? in
            let parts = line.split(separator: ":")
            guard parts.count >= 3, let day = Int(parts[0]), let kind = LoanLine.Kind(rawValue: String(parts[1])), let paise = Int64(parts[2]) else { return nil }
            return LoanLine(day: Day(stored: day), kind: kind, amount: Money(paise: paise), isWorkedOut: parts.count > 3)
        }
        return Loan(id: id, sanctioned: sanctioned.map { Money(paise: $0) }, disbursed: Money(paise: disbursed), rates: rates, emi: Money(paise: emi), emiDay: emiDay,
                    firstEMI: firstEMI == 0 ? nil : Day(stored: firstEMI), bankMonths: bankMonths, bankMonthsOn: bankMonthsOn == 0 ? nil : Day(stored: bankMonthsOn),
                    interestAnswer: answeredCheckpointID.map { InclusionChoice(checkpointID: $0, isIncluded: hasInterest) }, history: history)
    }
}

/// A subscription that is over.
@Model final class PastSubscriptionRecord: StoredRecord {
    var id = UUID()
    var name = ""
    var since = 0
    /// Days, or 0 when they aren't known.
    var cancelled = 0
    var paidUntil = 0
    var price: Int64 = 0
    var renewalPrice: Int64?
    /// Empty for one that was paid once.
    var frequency = ""
    var email = ""
    var notes = ""
    var accountID: UUID?
    var categoryID: UUID?

    init(_ past: PastSubscription) {
        id = past.id
        update(past)
    }

    var key: UUID { id }
    static func matching(_ id: UUID) -> Predicate<PastSubscriptionRecord> { #Predicate { $0.id == id } }

    func update(_ past: PastSubscription) {
        name = past.name
        (since, cancelled, paidUntil) = (past.since.stored, past.cancelled?.stored ?? 0, past.paidUntil?.stored ?? 0)
        (price, renewalPrice) = (past.price.paise, past.renewalPrice?.paise)
        frequency = past.frequency?.rawValue ?? ""
        (email, notes) = (past.email, past.notes)
        (accountID, categoryID) = (past.accountID, past.categoryID)
    }

    /// Nil for a frequency of a newer version, which must not turn into another one.
    var value: PastSubscription? {
        let often = Frequency(rawValue: frequency)
        guard often != nil || frequency.isEmpty else { return nil }
        return PastSubscription(id: id, name: name, since: Day(stored: since), cancelled: cancelled == 0 ? nil : Day(stored: cancelled), paidUntil: paidUntil == 0 ? nil : Day(stored: paidUntil),
                                price: Money(paise: price), renewalPrice: renewalPrice.map { Money(paise: $0) }, frequency: often, email: email, notes: notes,
                                accountID: accountID, categoryID: categoryID)
    }
}

/// Something the user starred, to add it again.
@Model final class StarRecord: StoredRecord {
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
        update(star)
    }

    var key: UUID { id }
    static func matching(_ id: UUID) -> Predicate<StarRecord> { #Predicate { $0.id == id } }

    func update(_ star: Star) {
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

@Model final class CategoryRecord: OrderedRecord {
    var id = UUID()
    var name = ""
    var emoji = ""
    var kind = CategoryKind.expense.rawValue
    var parentID: UUID?
    var order = 0
    var breaksStreak = true

    init(_ category: MoneyCategory) {
        id = category.id
        update(category)
    }

    var key: UUID { id }
    static func matching(_ id: UUID) -> Predicate<CategoryRecord> { #Predicate { $0.id == id } }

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
@Model final class BudgetRecord: StoredRecord {
    struct Key: Hashable { let categoryID: UUID?, month: Int }

    var id = UUID()
    /// Nil for the total.
    var categoryID: UUID?
    /// A number such as 202612.
    var month = 0
    var amount: Int64 = 0

    init(_ budget: Budget) {
        categoryID = budget.categoryID
        month = budget.from.stored
        update(budget)
    }

    var key: Key { Key(categoryID: categoryID, month: month) }
    static func key(of budget: Budget) -> Key { Key(categoryID: budget.categoryID, month: budget.from.stored) }
    static func matching(_ key: Key) -> Predicate<BudgetRecord> { 
        let (categoryID, month) = (key.categoryID, key.month)
        return #Predicate { $0.categoryID == categoryID && $0.month == month }
    }

    func update(_ budget: Budget) { amount = budget.amount.paise }

    var value: Budget { Budget(categoryID, from: Month(stored: month), amount: Money(paise: amount)) }
}

/// What the user said about one bill of a card.
@Model final class BillRecord: StoredRecord {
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

    var key: UUID { id }
    static func matching(_ id: UUID) -> Predicate<BillRecord> { #Predicate { $0.id == id } }

    func update(_ answer: BillAnswer) { (amount, dueDay, isPaid) = (answer.amount?.paise, answer.dueDay?.stored, answer.isPaid) }

    var value: BillAnswer {
        BillAnswer(cardID: cardID, month: Month(stored: month), amount: amount.map { Money(paise: $0) }, dueDay: dueDay.map { Day(stored: $0) }, isPaid: isPaid)
    }
}

/// A day the user said nothing avoidable was spent on.
@Model final class NoSpendRecord: StoredRecord {
    var id = UUID()
    var day = 0

    init(_ day: Day) { self.day = day.stored }

    var key: Int { day }
    static func key(of day: Day) -> Int { day.stored }
    static func matching(_ day: Int) -> Predicate<NoSpendRecord> { #Predicate { $0.day == day } }

    func update(_ day: Day) {}
}

/// A streak reward that was celebrated.
@Model final class RewardRecord: StoredRecord {
    var id = UUID()
    var days = 0
    /// First day of the streak it was celebrated in, so the next streak can earn it again.
    var streakStart = 0

    init(_ reward: MoneyState.Reward) {
        days = reward.days
        update(reward)
    }

    var key: Int { days }
    static func key(of reward: MoneyState.Reward) -> Int { reward.days }
    static func matching(_ days: Int) -> Predicate<RewardRecord> { #Predicate { $0.days == days } }

    func update(_ reward: MoneyState.Reward) { streakStart = reward.streakStart.stored }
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
