import Foundation
import MoneyCore
import Observation
import SwiftData

/// A confirmed figure and how far the app was off, or nil the first time.
public struct Confirmation: Identifiable, Hashable, Sendable {
    public let checkpoint: Checkpoint
    public let correction: Money?
    public var id: UUID { checkpoint.id }
}

/// Everything saved on this iPhone. Every change is an event: `StoreRules` works out what is stored after it, that is saved,
/// and only then is it shown. So the screen never shows something that isn't stored.
@MainActor @Observable
public final class MoneyStore {
    public private(set) var ledger = Ledger(accounts: [])
    public private(set) var categories = CategoryTree()
    public private(set) var budgets = BudgetPlan()
    /// Days the user said nothing avoidable was spent on. An avoidable spend on the same day wins.
    public private(set) var noSpendDays: Set<Day> = []
    public private(set) var pastSubscriptions: [PastSubscription] = []
    /// In the order they were starred.
    public private(set) var stars: [Star] = []
    public private(set) var today: Day
    /// What repeating entries added by themselves, until the user has been told.
    public private(set) var justAdded: [LedgerEntry] = []
    /// How many changes were saved since the app opened.
    public private(set) var changes = 0

    /// What the lists above are made from.
    private(set) var state = MoneyState()
    /// The pictures on entries. Removing one from an entry leaves it here, so that can be undone.
    @ObservationIgnored public let photos: PhotoStore
    @ObservationIgnored private let database: Database
    // The only two things from outside that decide what a change does.
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored let newID: () -> UUID

    public convenience init(container: ModelContainer, now: @escaping () -> Date = { Date() }, newID: @escaping () -> UUID = { UUID() }) throws {
        try self.init(database: Database(container), photos: PhotoStore(container: container), now: now, newID: newID)
    }

    init(database: Database, photos: PhotoStore, now: @escaping () -> Date, newID: @escaping () -> UUID) throws {
        (self.database, self.photos, self.now, self.newID) = (database, photos, now, newID)
        today = Day(now())
        show(try database.load())
        // When this fails, the next time the app opens tries again.
        try? send(.dayCame)
    }

    /// Storage at `url`, or in memory when nil. iCloud stays off until the paid Apple membership.
    public nonisolated static func container(at url: URL?) throws -> ModelContainer {
        let schema = Schema([AccountRecord.self, LimitGroupRecord.self, CheckpointRecord.self, EntryRecord.self, CategoryRecord.self, BudgetRecord.self,
                             NoSpendRecord.self, RewardRecord.self, EMIPlanRecord.self, BillRecord.self, RepeatRecord.self, StarRecord.self, PhotoRecord.self, PastSubscriptionRecord.self, LoanRecord.self])
        let configuration = url.map { ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    var date: Date { now() }

    // MARK: Changing

    /// The one way anything changes. All of it is saved, or none of it.
    public func send(_ event: StoreEvent) throws { try send([event]) }

    public func send(_ undo: Undo) throws {
        guard undo.onlyAfter == nil || undo.onlyAfter == changes else { throw StoreError.changedSince }
        try send(undo.events)
    }

    private func send(_ events: [StoreEvent]) throws {
        let new = try events.reduce(state) { try $0.after($1, at: Moment(now: now(), today: today, id: newID())) }
        guard new != state else { return }
        let isWhole = events.contains { if case .restored = $0 { true } else { false } }
        try database.save(new, over: state, isWhole: isWhole)
        changes += 1
        // Restoring and importing say what they did themselves.
        if events == [.dayCame] {
            let known = Set(state.entries.map(\.id))
            justAdded += new.entries.filter { $0.repeatID != nil && !known.contains($0.id) }
        }
        show(new)
    }

    private func show(_ new: MoneyState) {
        state = new
        ledger = new.ledger
        categories = CategoryTree(new.categories)
        budgets = BudgetPlan(new.budgets)
        noSpendDays = Set(new.noSpendDays)
        pastSubscriptions = new.pastSubscriptions
        stars = new.stars
    }

    /// Call when the app comes back to the front, in case midnight has passed. Adds what came due.
    public func refreshToday() {
        let day = Day(now())
        if day != today { today = day }
        try? send(.dayCame)
    }

    public func clearJustAdded() { justAdded = [] }

    // MARK: Accounts and cards

    /// Newest first.
    public func confirmations(for target: Checkpoint.Target) -> [Confirmation] {
        ledger.checkpoints.filter { $0.target == target }.sorted { $0.at > $1.at }
            .map { Confirmation(checkpoint: $0, correction: state.corrections[$0.id]) }
    }

    /// True when an entry on `day` could already be in the figure confirmed that same day.
    public func asksIfIncluded(accountID: UUID, day: Day) -> Bool {
        ledger.decidingCheckpoint(for: accountID)?.day == day
    }

    /// Adds the account or updates it. `figure` is the balance the user typed, or the available limit of the card or its group.
    public func save(_ account: Account, figure: Money?, limit: LimitChoice = .unchanged) throws { try send(.accountSaved(account, figure: figure, limit: limit)) }

    public func setHidden(_ isHidden: Bool, accountID: UUID) throws { try send(.accountHidden(accountID, isHidden)) }

    /// Takes cards off Home, or puts them back. Unlike hiding, they still count in the totals.
    public func setOffHome(_ isOffHome: Bool, accountIDs: [UUID]) throws { try send(.accountsOffHome(accountIDs, isOffHome)) }

    public func reorder(_ accountIDs: [UUID]) throws { try send(.accountsReordered(accountIDs)) }

    public func canDelete(_ accountID: UUID) -> Bool { !ledger.hasEntries(on: accountID) && !ledger.hasRepeats(on: accountID) }

    /// Deletes an account. One with entries needs to be told what happens to them.
    /// The result brings everything back, as long as nothing else was changed since.
    @discardableResult
    public func delete(accountID: UUID, _ removal: AccountRemoval? = nil) throws -> Undo { try sendWithWayBack(.accountDeleted(accountID, removal)) }

    /// For a change so big that taking it back means putting everything back.
    private func sendWithWayBack(_ event: StoreEvent) throws -> Undo {
        let before = state
        try send(event)
        return Undo(.restored(before), onlyAfter: changes)
    }

    /// Makes exactly `cardIDs` share this limit. A group nobody is left in is removed.
    public func save(_ group: LimitGroup, cardIDs: Set<UUID>, available: Money?) throws { try send(.limitShared(group, cardIDs: cardIDs, available: available)) }

    /// Saves the bank's figure. Entries in `pending` aren't in it yet, so they still count.
    /// For a loan around the end of a month, `hasInterest` says whether that month's interest is in it.
    public func confirm(_ target: Checkpoint.Target, amount: Money, pending: Set<ReviewItem.ID>, hasInterest: Bool? = nil) throws {
        try send(.figureConfirmed(target, amount, pending: pending, hasInterest: hasInterest))
    }

    // MARK: Bills

    /// The days printed on a card's statement. Changing them keeps the day they were first entered.
    public func setBillDays(statement: Int, due: Int, cardID: UUID) throws { try send(.billDaysSet(cardID: cardID, statement: statement, due: due)) }

    public func removeBillDays(cardID: UUID) throws { try send(.billDaysRemoved(cardID: cardID)) }

    /// Marks a bill as paid, or sets the bank's own amount or due day.
    public func save(_ answer: BillAnswer) throws { try send(.billAnswered(answer)) }

    /// Records a payment. With a bill it also counts as all of that bill, even when the app had worked out more.
    public func save(_ payment: LedgerEntry, closing bill: Bill?) throws { try send(.billPaid(payment, closing: bill)) }

    /// Ask before a change. It brings back what was said about this bill, or nothing.
    public func undo(of bill: Bill) -> Undo {
        Undo(answerBack(bill))
    }

    /// Ask before paying. It removes the payment, and brings back what was said about the bill it closed.
    public func undo(ofPaying payment: LedgerEntry, closing bill: Bill?) -> Undo {
        let payment = StoreEvent.entryDeleted(payment.id, stopsRepeat: false)
        return bill.map { Undo(payment, answerBack($0)) } ?? Undo(payment)
    }

    private func answerBack(_ bill: Bill) -> StoreEvent {
        ledger.billAnswers.first { $0.id == bill.id }.map(StoreEvent.billAnswered) ?? .billAnswerRemoved(bill.id)
    }

    /// Moves money from an account to a card. It is never counted as spending.
    public func payCardBill(from accountID: UUID, to cardID: UUID, amount: Money, day: Day, isInFromFigure: Bool, isInCardFigure: Bool) throws {
        try save(billPayment(from: accountID, to: cardID, amount: amount, day: day, isInFromFigure: isInFromFigure, isInCardFigure: isInCardFigure))
    }

    /// The entry a bill payment would create, also used to preview it.
    public func billPayment(from accountID: UUID, to cardID: UUID, amount: Money, day: Day, isInFromFigure: Bool, isInCardFigure: Bool) throws -> LedgerEntry {
        var draft = EntryDraft(id: newID(), kind: .transfer, day: day)
        (draft.accountID, draft.toAccountID, draft.amount, draft.note) = (accountID, cardID, amount, "Card bill")
        (draft.isInFromFigure, draft.isInToFigure) = (isInFromFigure, isInCardFigure)
        return try entry(from: draft)
    }

    // MARK: Categories and budgets

    /// Adds the category or updates it. A new or moved one goes last. Its kind is fixed once saved, and a sub-category has its parent's.
    public func save(_ category: MoneyCategory) throws { try send(.categorySaved(category)) }

    /// Puts these categories in this order. They must all have the same parent, and the others keep their place.
    public func reorder(categoryIDs: [UUID]) throws { try send(.categoriesReordered(categoryIDs)) }

    public func canDelete(categoryID: UUID) -> Bool { !ledger.hasEntries(in: categories.idsInside(categoryID)) && !repeats(categoryID: categoryID) }

    /// A repeating entry adds to this category, or to one inside it.
    public func repeats(categoryID: UUID) -> Bool { ledger.hasRepeats(in: categories.idsInside(categoryID)) }

    /// Deletes a category and everything inside it. One with entries stays, so past spending keeps its name.
    public func delete(categoryID: UUID) throws { try send(.categoryDeleted(categoryID)) }

    public func addStarterCategories() throws { try send(.categoriesStarted(MoneyCategory.starters(newID: newID))) }

    /// Sets the monthly budget of each category given, or of the total when nil, from this month on.
    /// No amount removes it. Earlier months keep the budget they had.
    public func setBudgets(_ amounts: [UUID?: Money?]) throws { try send(.budgetsSet(amounts)) }

    // MARK: Streaks

    public var streak: StreakReport { StreakReport(ledger: ledger, categories: categories, answers: noSpendDays, today: today) }

    /// The reward to celebrate now, or nil.
    public var newReward: Int? { streak.newReward(seen: Dictionary(uniqueKeysWithValues: state.rewards.map { ($0.days, $0.streakStart) })) }

    /// Answers these days with "no spend", or takes the answer back. Days still to come are left out.
    public func setNoSpend(_ days: Set<Day>, _ isNoSpend: Bool) throws { try send(.noSpendAnswered(days, isNoSpend)) }

    /// Every reward the current streak reached counts as celebrated.
    public func markRewardsSeen() throws { try send(.rewardsSeen) }

    // MARK: Entries

    /// The entry this draft would save, also used to preview it. Changing an old one keeps when it was added.
    public func entry(from draft: EntryDraft) throws -> LedgerEntry {
        guard draft.amount > .zero else { throw StoreError.amountMissing }
        guard let accountID = ledger.account(draft.accountID)?.id else { throw StoreError.accountMissing }
        let isTransfer = draft.kind == .transfer
        let old = ledger.activity.first { $0.id == draft.id }
        // An expense can also go to a loan, which it pays off.
        let paysLoan = draft.kind == .expense && draft.emi == nil && old?.isInstalment != true && ledger.account(draft.toAccountID)?.group == .loan
        let toID = isTransfer || paysLoan ? ledger.account(draft.toAccountID)?.id : nil
        if isTransfer, toID == nil { throw StoreError.accountMissing }
        guard toID != accountID else { throw StoreError.sameAccount }
        let categoryID = isTransfer ? nil : draft.categoryID
        if let categoryID, categories[categoryID]?.kind != draft.kind.categoryKind { throw StoreError.categoryNotAllowed }

        func choice(_ id: UUID?, isIncluded: Bool, old oldChoice: InclusionChoice?, oldID: UUID?) -> InclusionChoice? {
            guard let id else { return nil }
            if asksIfIncluded(accountID: id, day: draft.day) {
                return ledger.decidingCheckpoint(for: id).map { InclusionChoice(checkpointID: $0.id, isIncluded: isIncluded) }
            }
            // Not asked here, so an answer given while confirming stays.
            return old?.day == draft.day && oldID == id ? oldChoice : nil
        }
        return LedgerEntry(id: draft.id, kind: draft.kind, day: draft.day, createdAt: old?.createdAt ?? now(), amount: draft.amount,
                           fee: isTransfer ? draft.fee : .zero, original: isTransfer || old?.isInstalment == true ? nil : draft.original, accountID: accountID, toAccountID: toID, categoryID: categoryID,
                           note: draft.note.trimmingCharacters(in: .whitespacesAndNewlines),
                           details: draft.details.trimmingCharacters(in: .whitespacesAndNewlines),
                           photoIDs: Array(draft.photoIDs.prefix(LedgerEntry.mostPhotos)),
                           fromChoice: choice(accountID, isIncluded: draft.isInFromFigure, old: old?.fromChoice, oldID: old?.accountID),
                           toChoice: choice(toID, isIncluded: draft.isInToFigure, old: old?.toChoice, oldID: old?.toAccountID),
                           emi: old?.isInstalment == true ? old?.emi : nil, repeatID: old?.repeatID, isImported: old?.isImported ?? false)
    }

    /// The EMI this draft would save, also used to preview it. It keeps the ID of the purchase, so one takes the place of the other.
    public func plan(from draft: EntryDraft) throws -> EMIPlan {
        let purchase = try entry(from: draft)
        guard purchase.kind == .expense, ledger.account(purchase.accountID)?.group == .creditCard else { throw StoreError.cardNeeded }
        guard let terms = draft.emi, (2...EMIPlan.maxCount).contains(terms.count) else { throw StoreError.monthsMissing }
        let plan = EMIPlan(buying: purchase, terms: terms)
        guard plan.firstDay >= plan.purchaseDay else { throw StoreError.firstInstalmentTooEarly }
        // Banks round to whole rupees, so it may fall short by less than that each month.
        guard plan.purchasePrice - plan.instalmentAmount * plan.count < Money(rupees: Int64(plan.count)) else { throw StoreError.instalmentsTooLow }
        return plan
    }

    /// Adds the entry, or replaces the one it was made from.
    public func save(_ entry: LedgerEntry) throws { try send(.entriesSaved([entry])) }

    func save(_ entries: [LedgerEntry]) throws { try send(.entriesSaved(entries)) }

    /// Adds something bought on EMI, or replaces the EMI or purchase it was made from. Its instalments up to today are entries.
    public func save(_ plan: EMIPlan) throws { try send(.planSaved(plan, instalments: [])) }

    /// Deletes an entry, or something bought on EMI with all its instalments.
    public func delete(entryID: UUID) throws { try send(.entryDeleted(entryID, stopsRepeat: false)) }

    /// Every picture that something needs now.
    var photoIDs: Set<UUID> { state.photoIDs }

    /// Takes a picture off an entry or an EMI, and returns what is left.
    @discardableResult
    public func removePhoto(_ id: UUID, from entryID: UUID) throws -> LedgerEntry? {
        try send(.photoRemoved(id, entryID: entryID))
        return ledger.activity.first { $0.id == entryID }
    }

    /// Ask before a change. It brings back what was saved under this ID, an entry or an EMI, or removes it if there was nothing.
    public func undo(of id: UUID) -> Undo {
        if let plan = ledger.plan(id) { return Undo(.planSaved(plan, instalments: ledger.entries.filter { $0.emi?.planID == id })) }
        if let entry = ledger.entries.first(where: { $0.id == id }) { return Undo(.entriesSaved([entry])) }
        return Undo(.entryDeleted(id, stopsRepeat: !ledger.repeats.contains { $0.id == id }))
    }

    // MARK: Repeating entries

    /// Adds an entry, and what repeats it if anything does.
    public func save(_ entry: LedgerEntry, repeating terms: RepeatTerms?) throws {
        try send(terms.map { .entryRepeats(entry, $0) } ?? .entriesSaved([entry]))
    }

    /// Adds a repeat to an entry that is there already, or changes one. What it added before stays as it is.
    public func save(_ rule: RepeatRule) throws { try send(.repeatSaved(rule)) }

    /// The repeat this draft would save. It must be the draft of one that is there.
    public func repeatRule(from draft: EntryDraft) throws -> RepeatRule {
        let entry = EntryTemplate(try entry(from: draft))
        guard let old = ledger.repeats.first(where: { $0.id == draft.id }), let terms = draft.repeats else { throw StoreError.cannotRepeat }
        return old.changed(to: entry, terms, today: today)
    }

    /// What it added stays.
    public func stopRepeat(_ id: UUID) throws { try send(.repeatStopped(id)) }

    /// Ask before a change. It brings back the repeat as it was, or removes it if there was none.
    public func undo(ofRepeat id: UUID) -> Undo { Undo(ledger.repeats.first { $0.id == id }.map(StoreEvent.repeatSaved) ?? .repeatStopped(id)) }

    // MARK: Subscriptions

    /// The subscription this draft would save. It takes the place of the one with its ID, which can also be an ordinary repeating entry.
    public func subscription(from draft: SubscriptionDraft) throws -> RepeatRule {
        try draft.rule(replacing: ledger.repeats.first { $0.id == draft.id }, now: now(), today: today)
    }

    /// Ask before saving it. For a new one it also takes away the payment that is due today, which is added at once.
    public func undo(ofSaving rule: RepeatRule) -> Undo {
        guard !ledger.repeats.contains(where: { $0.id == rule.id }) else { return undo(ofRepeat: rule.id) }
        return Undo(events: [.repeatStopped(rule.id)] + rule.entries(through: today).map { .entryDeleted($0.id, stopsRepeat: false) })
    }

    /// Moves it to the history, with today as the day it was cancelled. `undo(ofRepeat:)` brings it back.
    public func cancelSubscription(_ id: UUID) throws { try send(.subscriptionCancelled(id)) }

    /// Adds one that is over, or changes it.
    public func save(_ past: PastSubscription) throws { try send(.pastSubscriptionSaved(past)) }

    public func deletePastSubscription(_ id: UUID) throws { try send(.pastSubscriptionRemoved(id)) }

    /// Ask before a change. It brings back the one in the history as it was, or removes it if there was none.
    public func undo(ofPast id: UUID) -> Undo { Undo(pastSubscriptions.first { $0.id == id }.map(StoreEvent.pastSubscriptionSaved) ?? .pastSubscriptionRemoved(id)) }

    // MARK: Loans

    /// Everything on the loan form: the account, what is owed on a new one, its details and the payment of its EMI.
    public func save(_ draft: LoanDraft) throws {
        let loan = try draft.loan(replacing: ledger.loan(draft.id), today: today), old = ledger.emiRule(of: draft.id)
        var account = ledger.account(draft.id) ?? Account(id: draft.id, name: "", group: .loan)
        account.name = draft.name
        var events = [StoreEvent.accountSaved(account, figure: nil, limit: .unchanged), .loanSaved(loan)]
        if draft.isNew, let owed = draft.owed {
            events.append(.figureConfirmed(.account(draft.id), -owed, pending: [], hasInterest: Loan.asksAboutInterest(on: today) ? draft.hasInterest : nil))
        }
        if let payment = draft.payment(for: loan, replacing: old, now: now(), today: today) { events.append(.repeatSaved(payment)) } else if let old { events.append(.repeatStopped(old.id)) }
        try send(events)
    }

    /// A new rate, EMI or tenure.
    public func save(_ loan: Loan) throws { try send(.loanSaved(loan)) }

    /// The account and its payments stay.
    public func removeLoanDetails(_ id: UUID) throws { try send(.loanRemoved(id)) }

    /// Ask before changing its details or taking them away.
    public func undo(ofLoan id: UUID) -> Undo { Undo(ledger.loan(id).map(StoreEvent.loanSaved) ?? .loanRemoved(id)) }

    /// Adds a payment to a loan, or changes one that repeats. The result takes it back.
    @discardableResult
    public func save(_ draft: LoanPaymentDraft) throws -> Undo {
        let entry = try draft.entry(loanName: ledger.account(draft.loanID)?.name ?? ""), old = ledger.repeats.first { $0.id == draft.id }
        // The same checks as for an entry the user types.
        var typed = EntryDraft(id: draft.id, kind: .expense, day: draft.first)
        typed.fill(from: entry)
        (typed.isInFromFigure, typed.isInToFigure) = (draft.isInAccountFigure, draft.isInLoanFigure)
        var single = try self.entry(from: typed)
        guard let rule = try draft.rule(entry, replacing: old, now: now(), today: today) else {
            let back = undo(of: single.id)
            try save(single)
            return back
        }
        guard old == nil, let first = rule.entries(through: today).first else {
            let back = old.flatMap { rule in ledger.loans.first { $0.emiRuleID == rule.id } }.map(StoreEvent.loanSaved)
            let undo = Undo(events: [undo(ofSaving: rule).events, [back].compactMap(\.self)].flatMap(\.self))
            try save(rule)
            return undo
        }
        // The one of today has to remember the answers, so it is added before the payment would add it.
        let back = undo(ofSaving: rule), choices = (single.fromChoice, single.toChoice)
        single = first
        (single.fromChoice, single.toChoice) = choices
        try send([.entriesSaved([single]), .repeatSaved(rule)])
        return back
    }

    // MARK: Stars

    /// The star that adds exactly this entry again.
    public func star(for entry: LedgerEntry) -> Star? {
        let entry = EntryTemplate(entry)
        return stars.first { $0.entry == entry }
    }

    public func star(_ entry: EntryTemplate) throws {
        guard !stars.contains(where: { $0.entry == entry }) else { return }
        try save(Star(id: newID(), addedAt: now(), entry: entry))
    }

    /// Also puts back one that was removed, in its old place.
    public func save(_ star: Star) throws { try send(.starSaved(star)) }

    public func unstar(_ id: UUID) throws { try send(.starRemoved(id)) }

    // MARK: Widgets

    /// What the widgets show from today on. Worked out away from the screen, because each day looks at every entry.
    public func glances(days: Int) async -> [Glance] {
        let state = state, today = today
        return await Task.detached { state.glances(from: today, days: days) }.value
    }

    // MARK: Import

    public var importedCount: Int { state.importedIDs.count }

    /// Saves an import. The result takes it back, as long as nothing else was changed since.
    @discardableResult
    public func apply(_ changes: ImportChanges) throws -> Undo { try sendWithWayBack(.imported(changes)) }

    /// Takes out what was imported. Accounts, categories, confirmed balances and everything added in the app stay.
    @discardableResult
    public func removeImported() throws -> Undo { try sendWithWayBack(.importRemoved) }

    // MARK: Backup

    /// Nothing worth a backup.
    public var isEmpty: Bool { state.isEmpty }

    /// Everything stored now.
    public func backup() -> Backup { Backup(madeAt: now(), state: state) }

    /// Replaces everything with what is in the backup.
    @discardableResult
    public func restore(_ backup: Backup) throws -> Undo { try sendWithWayBack(.restored(backup.state)) }
}
