import Foundation
import MoneyCore
import Observation
import SwiftData

public enum StoreError: LocalizedError, Equatable {
    case nameMissing, nameTaken, typeFixed, availableLimitNeeded, limitMissing, hasEntries, amountMissing, sameAccount
    case accountMissing, categoryNotAllowed
    case categoryNameTaken, parentNotAllowed, categoryInUse
    case cardNeeded, monthsMissing, instalmentsTooLow, firstInstalmentTooEarly
    case billDaysMissing
    case hasRepeats, categoryRepeats, cannotRepeat
    case accountGone, changedSince

    public var errorDescription: String? {
        switch self {
        case .nameMissing: "Enter a name."
        case .nameTaken: "You already have an account with this name."
        case .typeFixed: "A card can't become a bank account, or the other way round. Add a new account instead."
        case .availableLimitNeeded: "The limit changed. Enter the available limit your bank app shows now."
        case .limitMissing: "Enter the limit."
        case .hasEntries: "This account has entries. Hide it instead, so your history stays right."
        case .amountMissing: "Enter an amount."
        case .sameAccount: "Choose two different accounts."
        case .accountMissing: "Choose an account."
        case .categoryNotAllowed: "This category doesn't fit here. Choose another one."
        case .categoryNameTaken: "You already have a category with this name here."
        case .parentNotAllowed: "A sub-category can only go inside a main category."
        case .categoryInUse: "This category has entries, so it can't be deleted."
        case .cardNeeded: "Buying on EMI needs a credit card. Choose a card."
        case .monthsMissing: "Choose from 2 to \(EMIPlan.maxCount) months."
        case .instalmentsTooLow: "These instalments add up to less than the price."
        case .firstInstalmentTooEarly: "The first instalment can't be before the purchase."
        case .billDaysMissing: "Choose both the statement day and the due day."
        case .hasRepeats: "A repeating entry uses this account. Stop it first, or hide the account instead."
        case .categoryRepeats: "A repeating entry uses this category. Stop it or change it first."
        case .cannotRepeat: "A refund or an EMI can't repeat."
        case .accountGone: "Its account was deleted, so it can't come back."
        case .changedSince: "Something else was changed since, so this can't be undone."
        }
    }
}

/// Where a card's limit comes from.
public enum LimitChoice: Hashable, Sendable {
    case unchanged, own
    case shared(LimitGroup)
}

/// A confirmed figure and how far the app was off, or nil the first time.
public struct Confirmation: Identifiable, Hashable, Sendable {
    public let checkpoint: Checkpoint
    public let correction: Money?
    public var id: UUID { checkpoint.id }
}

/// Everything saved on this iPhone. Each change is saved first and only then shown,
/// so the screen never shows something that isn't stored.
@MainActor @Observable
public final class MoneyStore {
    public private(set) var ledger = Ledger(accounts: [])
    public private(set) var categories = CategoryTree()
    public private(set) var budgets = BudgetPlan()
    /// Days the user said nothing avoidable was spent on. An avoidable spend on the same day wins.
    public private(set) var noSpendDays: Set<Day> = []
    /// In the order they were starred.
    public private(set) var stars: [Star] = []
    public private(set) var today: Day
    /// What repeating entries added by themselves, until the user has been told.
    public private(set) var justAdded: [LedgerEntry] = []
    /// How many changes were saved since the app opened.
    public private(set) var changes = 0

    private var corrections: [UUID: Money] = [:]
    /// For each reward, the first day of the streak it was last celebrated in.
    private var seenRewards: [Int: Day] = [:]
    /// The pictures on entries. Removing one from an entry leaves it here, so that can be undone.
    @ObservationIgnored public let photos: PhotoStore
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let now: () -> Date

    public init(container: ModelContainer, now: @escaping () -> Date = { Date() }) throws {
        photos = PhotoStore(container: container)
        context = ModelContext(container)
        context.autosaveEnabled = false
        self.now = now
        today = Day(now())
        try reload(entries: .reread)
        addWhatIsDue()
    }

    /// Storage at `url`, or in memory when nil. iCloud stays off until the paid Apple membership.
    public nonisolated static func container(at url: URL?) throws -> ModelContainer {
        let schema = Schema([AccountRecord.self, LimitGroupRecord.self, CheckpointRecord.self, EntryRecord.self, CategoryRecord.self, BudgetRecord.self,
                             NoSpendRecord.self, RewardRecord.self, EMIPlanRecord.self, BillRecord.self, RepeatRecord.self, StarRecord.self, PhotoRecord.self])
        let configuration = url.map { ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    var date: Date { now() }

    /// Call when the app comes back to the front, in case midnight has passed.
    public func refreshToday() {
        let day = Day(now())
        if day != today { today = day }
        addWhatIsDue()
    }

    /// Adds the EMI instalments and repeating entries that came due. When that fails, the next time the app opens tries again.
    /// Restoring and importing say what they did themselves.
    private func addWhatIsDue(tells: Bool = true) {
        let instalments = ledger.plans.flatMap { $0.missingEntries(posted: ledger.entries, through: today) }, repeats = ledger.dueRepeats(on: today)
        guard !instalments.isEmpty || !repeats.rules.isEmpty else { return }
        do {
            try change(entries: .edited(put: instalments + repeats.entries, removed: [])) {
                try put(instalments + repeats.entries)
                for rule in repeats.rules { try put(rule) }
            }
            if tells { justAdded += repeats.entries }
        } catch {}
    }

    public func clearJustAdded() { justAdded = [] }

    // MARK: Reading

    /// Newest first.
    public func confirmations(for target: Checkpoint.Target) -> [Confirmation] {
        ledger.checkpoints.filter { $0.target == target }.sorted { $0.at > $1.at }
            .map { Confirmation(checkpoint: $0, correction: corrections[$0.id]) }
    }

    /// True when an entry on `day` could already be in the figure confirmed that same day.
    public func asksIfIncluded(accountID: UUID, day: Day) -> Bool {
        ledger.decidingCheckpoint(for: accountID)?.day == day
    }

    public func canDelete(_ accountID: UUID) -> Bool {
        !hasEntries(accountID) && !ledger.repeats.contains { $0.entry.uses(accountID) }
    }

    private func hasEntries(_ accountID: UUID) -> Bool { ledger.activity.contains { $0.accountID == accountID || $0.toAccountID == accountID } }

    // MARK: Accounts

    /// Adds the account or updates it. `figure` is the balance the user typed, or the available limit of the card or its group.
    public func save(_ account: Account, figure: Money?, limit: LimitChoice = .unchanged) throws {
        var account = account
        account.name = account.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !account.name.isEmpty else { throw StoreError.nameMissing }
        guard !ledger.accounts.contains(where: { $0.id != account.id && $0.name.caseInsensitiveCompare(account.name) == .orderedSame }) else {
            throw StoreError.nameTaken
        }
        let old = ledger.account(account.id)
        if let old {
            guard (old.group == .creditCard) == (account.group == .creditCard) else { throw StoreError.typeFixed }
        }
        account.billDays?.since = old?.billDays?.since ?? today
        var sharedGroup: LimitGroup?
        if case .shared(let group) = limit {
            sharedGroup = try checked(group, available: figure)
        } else if account.group == .creditCard {
            let isGrouped = limit == .unchanged && old?.limitGroupID != nil
            if !isGrouped, figure != nil, account.creditLimit <= .zero { throw StoreError.limitMissing }
            if !isGrouped, let old, old.creditLimit != account.creditLimit, figure == nil,
               ledger.latestCheckpoint(for: .account(account.id)) != nil {
                throw StoreError.availableLimitNeeded
            }
        }
        try change {
            let id = account.id
            if let record = try record(AccountRecord.self, where: #Predicate { $0.id == id }) {
                record.update(account)
            } else {
                context.insert(AccountRecord(account, order: try nextOrder()))
            }
            if let group = sharedGroup {
                let members = Set(ledger.cards(in: .limitGroup(group.id)).map(\.id)).union([id])
                try apply(group, cardIDs: members, available: figure)
            } else {
                if limit == .own { try record(AccountRecord.self, where: #Predicate { $0.id == id })?.limitGroupID = nil }
                if let figure { try addCheckpoint(.account(id), figure) }
                try removeEmptyGroups()
            }
        }
    }

    public func setHidden(_ isHidden: Bool, accountID: UUID) throws {
        try change { try record(AccountRecord.self, where: #Predicate { $0.id == accountID })?.isHidden = isHidden }
    }

    /// Takes cards off Home, or puts them back. Unlike hiding, they still count in the totals.
    public func setOffHome(_ isOffHome: Bool, accountIDs: [UUID]) throws {
        try change {
            for record in try context.fetch(FetchDescriptor<AccountRecord>()) where accountIDs.contains(record.id) { record.isOffHome = isOffHome }
        }
    }

    public func reorder(_ accountIDs: [UUID]) throws {
        try change {
            let position = Dictionary(accountIDs.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            for record in try context.fetch(FetchDescriptor<AccountRecord>()) {
                record.order = position[record.id] ?? accountIDs.count + record.order
            }
        }
    }

    /// Deletes an account. One with entries needs to be told what happens to them.
    /// The result brings everything back, as long as nothing else was changed since.
    @discardableResult
    public func delete(accountID: UUID, _ removal: AccountRemoval? = nil) throws -> @MainActor () throws -> Void {
        guard removal != nil || canDelete(accountID) else { throw hasEntries(accountID) ? StoreError.hasEntries : .hasRepeats }
        var place: UUID?
        if case .movingEntries(let id) = removal {
            guard ledger.placesToMove(from: accountID).contains(where: { $0.id == id }) else { throw StoreError.accountMissing }
            place = id
        }
        let before = backup(), left = ledger.removing(accountID, removal ?? .withEntries)
        let kept = Dictionary(uniqueKeysWithValues: left.entries.map { ($0.id, $0) }), own = ledger.entries.filter { kept[$0.id] != $0 }
        try change(entries: .edited(put: own.compactMap { kept[$0.id] }, removed: Set(own.map(\.id)))) {
            for record in try context.fetch(FetchDescriptor<EntryRecord>(predicate: #Predicate { $0.accountID == accountID || $0.toAccountID == accountID })) {
                if let entry = kept[record.id] { record.update(entry) } else { context.delete(record) }
            }
            // On other accounts only instalments change, when their EMI goes.
            try put(own.filter { !$0.uses(accountID) }.compactMap { kept[$0.id] })
            for record in try context.fetch(FetchDescriptor<EMIPlanRecord>()) where left.plan(record.id) != record.value {
                if let plan = left.plan(record.id) { record.update(plan) } else { context.delete(record) }
            }
            for old in ledger.repeats where old.entry.uses(accountID) {
                let id = old.id
                if let rule = left.repeats.first(where: { $0.id == id }) { try put(rule) } else { try remove(RepeatRecord.self, where: #Predicate { $0.id == id }) }
            }
            for old in stars where old.entry.uses(accountID) {
                let id = old.id
                try remove(StarRecord.self, where: #Predicate { $0.id == id })
                if let star = old.moved(from: accountID, to: place) { context.insert(StarRecord(star)) }
            }
            try remove(AccountRecord.self, where: #Predicate { $0.id == accountID })
            try remove(CheckpointRecord.self, where: #Predicate { $0.targetID == accountID })
            try remove(BillRecord.self, where: #Predicate { $0.cardID == accountID })
            try removeEmptyGroups()
        }
        let after = changes
        return {
            guard self.changes == after else { throw StoreError.changedSince }
            try self.restore(before)
        }
    }

    // MARK: Bills

    /// The days printed on a card's statement. Changing them keeps the day they were first entered.
    public func setBillDays(statement: Int, due: Int, cardID: UUID) throws {
        let days = BillDays(statement: statement, due: due, since: ledger.account(cardID)?.billDays?.since ?? today)
        try change { try record(AccountRecord.self, where: #Predicate { $0.id == cardID })?.set(days) }
    }

    public func removeBillDays(cardID: UUID) throws {
        try change { try record(AccountRecord.self, where: #Predicate { $0.id == cardID })?.set(nil) }
    }

    /// Marks a bill as paid, or sets the bank's own amount or due day.
    public func save(_ answer: BillAnswer) throws { try change { try put(answer) } }

    /// Records a payment. With a bill it also counts as all of that bill, even when the app had worked out more.
    public func save(_ payment: LedgerEntry, closing bill: Bill?) throws {
        let payment = try fitting(payment)
        try change(entries: .edited(put: [payment], removed: [])) {
            try put([payment])
            guard var answer = bill?.currentAnswer else { return }
            answer.isPaid = true
            try put(answer)
        }
    }

    /// Ask before a change. It brings back what was said about this bill, or nothing.
    public func undo(of bill: Bill) -> @MainActor () throws -> Void {
        let id = bill.id
        if let answer = ledger.billAnswers.first(where: { $0.id == id }) { return { try self.save(answer) } }
        return { try self.change { try self.remove(BillRecord.self, where: #Predicate { $0.id == id }) } }
    }

    private func put(_ answer: BillAnswer) throws {
        guard answer.amount.map({ $0 >= .zero }) ?? true else { throw StoreError.amountMissing }
        try requireAccounts(answer.cardID)
        let id = answer.id
        if let record = try record(BillRecord.self, where: #Predicate { $0.id == id }) { record.update(answer) } else { context.insert(BillRecord(answer)) }
    }

    // MARK: Shared limits

    /// Makes exactly `cardIDs` share this limit. A group nobody is left in is removed.
    public func save(_ group: LimitGroup, cardIDs: Set<UUID>, available: Money?) throws {
        let group = cardIDs.isEmpty ? group : try checked(group, available: available)
        try change { try apply(group, cardIDs: cardIDs, available: available) }
    }

    private func checked(_ group: LimitGroup, available: Money?) throws -> LimitGroup {
        var group = group
        group.name = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !group.name.isEmpty else { throw StoreError.nameMissing }
        guard group.limit > .zero else { throw StoreError.limitMissing }
        if let old = ledger.groups.first(where: { $0.id == group.id }), old.limit != group.limit, available == nil,
           ledger.latestCheckpoint(for: .limitGroup(group.id)) != nil {
            throw StoreError.availableLimitNeeded
        }
        return group
    }

    private func apply(_ group: LimitGroup, cardIDs: Set<UUID>, available: Money?) throws {
        let groupID = group.id
        if let record = try record(LimitGroupRecord.self, where: #Predicate { $0.id == groupID }) {
            (record.name, record.limit) = (group.name, group.limit.paise)
        } else {
            context.insert(LimitGroupRecord(group))
        }
        for card in try context.fetch(FetchDescriptor<AccountRecord>()) {
            if cardIDs.contains(card.id) {
                card.limitGroupID = groupID
            } else if card.limitGroupID == groupID {
                card.limitGroupID = nil
            }
        }
        if let available, !cardIDs.isEmpty { try addCheckpoint(.limitGroup(groupID), available) }
        try removeEmptyGroups()
    }

    private func removeEmptyGroups() throws {
        let used = Set(try context.fetch(FetchDescriptor<AccountRecord>()).compactMap(\.limitGroupID))
        for group in try context.fetch(FetchDescriptor<LimitGroupRecord>()) where !used.contains(group.id) {
            let id = group.id
            try remove(CheckpointRecord.self, where: #Predicate { $0.targetID == id })
            context.delete(group)
        }
    }

    // MARK: Categories

    /// Adds the category or updates it. A new or moved one goes last. Its kind is fixed once saved, and a sub-category has its parent's.
    public func save(_ category: MoneyCategory) throws {
        var category = category
        let typed = Emoji.split(category.name)
        if category.emoji.isEmpty { category.emoji = typed.emoji }
        category.name = category.emoji == typed.emoji ? typed.name : category.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !category.name.isEmpty else { throw StoreError.nameMissing }

        let old = categories[category.id]
        if let old { category.kind = old.kind }
        if let parentID = category.parentID {
            guard let parent = categories[parentID], parent.parentID == nil, parentID != category.id,
                  categories.subcategories(of: category.id).isEmpty, old == nil || parent.kind == category.kind else { throw StoreError.parentNotAllowed }
            category.kind = parent.kind
        }
        guard !categories.all.contains(where: {
            $0.id != category.id && $0.kind == category.kind && $0.parentID == category.parentID && $0.name.caseInsensitiveCompare(category.name) == .orderedSame
        }) else { throw StoreError.categoryNameTaken }

        try change {
            let id = category.id
            let last = (try context.fetch(FetchDescriptor<CategoryRecord>()).map(\.order).max() ?? -1) + 1
            if let record = try record(CategoryRecord.self, where: #Predicate { $0.id == id }) {
                if record.parentID != category.parentID { record.order = last }
                record.update(category)
            } else {
                context.insert(CategoryRecord(category, order: last))
            }
        }
    }

    /// Puts these categories in this order. They must all have the same parent, and the others keep their place.
    public func reorder(categoryIDs: [UUID]) throws {
        try change {
            let position = Dictionary(categoryIDs.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            for record in try context.fetch(FetchDescriptor<CategoryRecord>()) {
                if let place = position[record.id] { record.order = place }
            }
        }
    }

    public func canDelete(categoryID: UUID) -> Bool {
        !hasEntries(categoryID: categoryID) && !repeats(categoryID: categoryID)
    }

    private func hasEntries(categoryID: UUID) -> Bool {
        let ids = idsInside(categoryID)
        return ledger.activity.contains { $0.categoryID.map(ids.contains) ?? false }
    }

    /// A repeating entry adds to this category, or to one inside it.
    public func repeats(categoryID: UUID) -> Bool {
        let ids = idsInside(categoryID)
        return ledger.repeats.contains { $0.entry.categoryID.map(ids.contains) ?? false }
    }

    private func idsInside(_ categoryID: UUID) -> Set<UUID> { Set(categories.subcategories(of: categoryID).map(\.id)).union([categoryID]) }

    /// Deletes a category and everything inside it. One with entries stays, so past spending keeps its name.
    public func delete(categoryID: UUID) throws {
        guard canDelete(categoryID: categoryID) else { throw hasEntries(categoryID: categoryID) ? StoreError.categoryInUse : .categoryRepeats }
        let ids = categories.subcategories(of: categoryID).map(\.id) + [categoryID]
        try change {
            for id in ids {
                try remove(CategoryRecord.self, where: #Predicate { $0.id == id })
                try remove(BudgetRecord.self, where: #Predicate { $0.categoryID == id })
            }
        }
    }

    public func addStarterCategories() throws {
        guard categories.all.isEmpty else { return }
        try change { for (order, category) in MoneyCategory.starters.enumerated() { context.insert(CategoryRecord(category, order: order)) } }
    }

    // MARK: Budgets

    /// Sets the monthly budget of each category given, or of the total when nil, from this month on.
    /// No amount removes it. Earlier months keep the budget they had.
    public func setBudgets(_ amounts: [UUID?: Money?]) throws {
        for (categoryID, amount) in amounts {
            if let categoryID, categories[categoryID]?.kind != .expense { throw StoreError.categoryNotAllowed }
            if let amount, amount <= .zero { throw StoreError.amountMissing }
        }
        try change {
            for (categoryID, amount) in amounts {
                let budget = Budget(categoryID, from: today.inMonth, amount: amount ?? .zero)
                let month = budget.from.stored
                if let record = try record(BudgetRecord.self, where: #Predicate { $0.categoryID == categoryID && $0.month == month }) {
                    record.amount = budget.amount.paise
                } else {
                    context.insert(BudgetRecord(budget))
                }
            }
        }
    }

    // MARK: Streaks

    public var streak: StreakReport { StreakReport(ledger: ledger, categories: categories, answers: noSpendDays, today: today) }

    /// The reward to celebrate now, or nil.
    public var newReward: Int? { streak.newReward(seen: seenRewards) }

    /// Answers these days with "no spend", or takes the answer back. Days still to come are left out.
    public func setNoSpend(_ days: Set<Day>, _ isNoSpend: Bool) throws {
        try change {
            if isNoSpend {
                for day in days where day <= today && !noSpendDays.contains(day) { context.insert(NoSpendRecord(day)) }
            } else {
                for day in days.map(\.stored) { try remove(NoSpendRecord.self, where: #Predicate { $0.day == day }) }
            }
        }
    }

    /// Every reward the current streak reached counts as celebrated, so a small one doesn't follow a big one.
    public func markRewardsSeen() throws {
        let streak = streak
        guard let start = streak.start else { return }
        try change {
            for days in streak.reached {
                if let record = try record(RewardRecord.self, where: #Predicate { $0.days == days }) {
                    record.streakStart = start.stored
                } else {
                    context.insert(RewardRecord(days: days, streakStart: start))
                }
            }
        }
    }

    // MARK: Confirming

    /// Saves the bank's figure. Entries in `pending` aren't in it yet, so they still count.
    public func confirm(_ target: Checkpoint.Target, amount: Money, pending: Set<ReviewItem.ID>) throws {
        let expected = ledger.figure(for: target, on: today)
        try change(entries: pending.isEmpty ? .same : .reread) {
            let checkpoint = try addCheckpoint(target, amount)
            let entryIDs = Set(pending.map(\.entryID))
            if !entryIDs.isEmpty {
                for entry in try context.fetch(FetchDescriptor<EntryRecord>()) where entryIDs.contains(entry.id) {
                    for side in [LedgerEntry.Side.from, .to] where pending.contains(ReviewItem.ID(entryID: entry.id, side: side)) {
                        entry.set(InclusionChoice(checkpointID: checkpoint.id, isIncluded: false), side: side)
                    }
                }
                for plan in try context.fetch(FetchDescriptor<EMIPlanRecord>()) where entryIDs.contains(plan.id) {
                    plan.set(InclusionChoice(checkpointID: checkpoint.id, isIncluded: false))
                }
            }
            guard let expected else { return }
            let result = try readLedger(entries: pending.isEmpty ? .same : .reread).figure(for: target, on: today) ?? amount
            checkpoint.correction = (result - expected).paise
        }
    }

    @discardableResult
    private func addCheckpoint(_ target: Checkpoint.Target, _ amount: Money) throws -> CheckpointRecord {
        // The newest figure must win even if the phone's clock was moved back.
        let earliest = ledger.latestCheckpoint(for: target)?.at.addingTimeInterval(0.001) ?? .distantPast
        let record = CheckpointRecord(Checkpoint(target: target, day: today, at: max(now(), earliest), amount: amount))
        context.insert(record)
        return record
    }

    // MARK: Entries

    /// Moves money from an account to a card. It is never counted as spending.
    public func payCardBill(from accountID: UUID, to cardID: UUID, amount: Money, day: Day, isInFromFigure: Bool, isInCardFigure: Bool) throws {
        try save(billPayment(from: accountID, to: cardID, amount: amount, day: day, isInFromFigure: isInFromFigure, isInCardFigure: isInCardFigure))
    }

    /// The entry a bill payment would create, also used to preview it.
    public func billPayment(from accountID: UUID, to cardID: UUID, amount: Money, day: Day, isInFromFigure: Bool, isInCardFigure: Bool) throws -> LedgerEntry {
        var draft = EntryDraft(kind: .transfer, day: day)
        (draft.accountID, draft.toAccountID, draft.amount, draft.note) = (accountID, cardID, amount, "Card bill")
        (draft.isInFromFigure, draft.isInToFigure) = (isInFromFigure, isInCardFigure)
        return try entry(from: draft)
    }

    /// The entry this draft would save, also used to preview it. Changing an old one keeps when it was added.
    public func entry(from draft: EntryDraft) throws -> LedgerEntry {
        guard draft.amount > .zero else { throw StoreError.amountMissing }
        guard let accountID = ledger.account(draft.accountID)?.id else { throw StoreError.accountMissing }
        let isTransfer = draft.kind == .transfer
        let toID = isTransfer ? ledger.account(draft.toAccountID)?.id : nil
        if isTransfer {
            guard let toID else { throw StoreError.accountMissing }
            guard toID != accountID else { throw StoreError.sameAccount }
        }
        let categoryID = isTransfer ? nil : draft.categoryID
        if let categoryID, categories[categoryID]?.kind != draft.kind.categoryKind { throw StoreError.categoryNotAllowed }

        let old = ledger.activity.first { $0.id == draft.id }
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

    /// Adds the entry, or replaces the one it was made from. Also puts back one that was deleted or changed.
    public func save(_ entry: LedgerEntry) throws { try save([entry]) }

    func save(_ entries: [LedgerEntry]) throws {
        let entries = try entries.map(fitting)
        // Saved as a normal purchase again, so its EMI goes.
        let plans = entries.map(\.id).filter { ledger.plan($0) != nil }, instalments = Set(plans.flatMap(instalmentIDs))
        try change(entries: .edited(put: entries, removed: instalments)) {
            try put(entries)
            for id in plans { try remove(EMIPlanRecord.self, where: #Predicate { $0.id == id }) }
            for id in instalments { try remove(EntryRecord.self, where: #Predicate { $0.id == id }) }
            for link in entries.compactMap(\.emi) { try setSkipped(link, false) }
        }
    }

    /// Adds something bought on EMI, or replaces the EMI or purchase it was made from. Its instalments up to today are entries.
    public func save(_ plan: EMIPlan) throws { try save(plan, with: []) }

    /// `instalments` are the ones to bring back as they were. The others are made from the plan.
    private func save(_ plan: EMIPlan, with instalments: [LedgerEntry]) throws {
        try requireAccounts(plan.cardID)
        var plan = plan
        plan.categoryID = existing(plan.categoryID)
        let id = plan.id
        // One on an account that is gone is made again, on the card.
        let old = instalments.filter { ledger.account($0.accountID) != nil }.map { entry in
            var entry = entry
            entry.categoryID = existing(entry.categoryID)
            return entry
        }
        let due = old + plan.missingEntries(posted: old, through: today)
        let gone = instalmentIDs(of: id).union([id]).subtracting(due.map(\.id))
        try change(entries: .edited(put: due, removed: gone)) {
            if let record = try record(EMIPlanRecord.self, where: #Predicate { $0.id == id }) { record.update(plan) } else { context.insert(EMIPlanRecord(plan)) }
            try put(due)
            for id in gone { try remove(EntryRecord.self, where: #Predicate { $0.id == id }) }
        }
    }

    /// What Undo brings back can be older than a deleted account or category. Without its account it can't come back,
    /// because nothing could be backed up any more. Without its category it can.
    private func fitting(_ entry: LedgerEntry) throws -> LedgerEntry {
        try requireAccounts(entry.accountID, entry.toAccountID)
        var entry = entry
        entry.categoryID = existing(entry.categoryID)
        if let link = entry.emi, ledger.plan(link.planID) == nil { entry.emi = nil }
        return entry
    }

    private func requireAccounts(_ ids: UUID?...) throws {
        guard ids.allSatisfy({ $0 == nil || ledger.account($0) != nil }) else { throw StoreError.accountGone }
    }

    private func existing(_ categoryID: UUID?) -> UUID? { categoryID.flatMap { categories[$0]?.id } }

    private func put(_ entries: [LedgerEntry]) throws {
        let known = Set(ledger.entries.map(\.id))
        for entry in entries {
            let id = entry.id
            if known.contains(id), let record = try record(EntryRecord.self, where: #Predicate { $0.id == id }) {
                record.update(entry)
            } else {
                context.insert(EntryRecord(entry))
            }
        }
    }

    private func instalmentIDs(of planID: UUID) -> Set<UUID> { Set(ledger.entries.filter { $0.emi?.planID == planID }.map(\.id)) }

    /// Deletes an entry, or something bought on EMI with all its instalments.
    public func delete(entryID: UUID) throws {
        let gone = instalmentIDs(of: entryID).union([entryID]), link = ledger.entries.first { $0.id == entryID }?.emi
        try change(entries: .edited(put: [], removed: gone)) {
            if let link { try setSkipped(link, true) }
            try remove(EMIPlanRecord.self, where: #Predicate { $0.id == entryID })
            for id in gone { try remove(EntryRecord.self, where: #Predicate { $0.id == id }) }
        }
    }

    /// A deleted instalment would be added again otherwise.
    private func setSkipped(_ link: EMILink, _ isSkipped: Bool) throws {
        guard var plan = ledger.plan(link.planID), plan.skipped.contains(link.number) != isSkipped else { return }
        if isSkipped { plan.skipped.insert(link.number) } else { plan.skipped.remove(link.number) }
        let id = plan.id
        try record(EMIPlanRecord.self, where: #Predicate { $0.id == id })?.update(plan)
    }

    /// Every picture that something needs now.
    var photoIDs: Set<UUID> { Set(ledger.activity.flatMap(\.photoIDs)) }

    /// Takes a picture off an entry or an EMI, and returns what is left.
    @discardableResult
    public func removePhoto(_ id: UUID, from entryID: UUID) throws -> LedgerEntry? {
        if var plan = ledger.plan(entryID) {
            plan.photoIDs.removeAll { $0 == id }
            try save(plan)
        } else if var entry = ledger.entries.first(where: { $0.id == entryID }) {
            entry.photoIDs.removeAll { $0 == id }
            try save(entry)
        }
        return ledger.activity.first { $0.id == entryID }
    }

    /// Ask before a change. It brings back what was saved under this ID, an entry or an EMI, or removes it if there was nothing.
    public func undo(of id: UUID) -> @MainActor () throws -> Void {
        if let plan = ledger.plan(id) {
            let instalments = ledger.entries.filter { $0.emi?.planID == id }
            return { try self.save(plan, with: instalments) }
        }
        if let entry = ledger.entries.first(where: { $0.id == id }) { return { try self.save(entry) } }
        let hadRepeat = ledger.repeats.contains { $0.id == id }
        return {
            try self.delete(entryID: id)
            if !hadRepeat { try self.stopRepeat(id) }
        }
    }

    // MARK: Repeating entries

    /// Adds an entry, and what repeats it if anything does.
    public func save(_ entry: LedgerEntry, repeating terms: RepeatTerms?) throws {
        guard let terms else { return try save(entry) }
        guard entry.kind != .refund, entry.emi == nil else { throw StoreError.cannotRepeat }
        let entry = try fitting(entry)
        try change(entries: .edited(put: [entry], removed: [])) {
            try put([entry])
            try put(RepeatRule(repeating: entry, terms, today: today))
        }
    }

    /// Adds a repeat to an entry that is there already, or changes one. What it added before stays as it is.
    public func save(_ rule: RepeatRule) throws {
        guard rule.entry.kind != .refund else { throw StoreError.cannotRepeat }
        try requireAccounts(rule.entry.accountID, rule.entry.toAccountID)
        var rule = rule
        rule.entry.categoryID = existing(rule.entry.categoryID)
        try change { try put(rule) }
    }

    /// The repeat this draft would save. It must be the draft of one that is there.
    public func repeatRule(from draft: EntryDraft) throws -> RepeatRule {
        let entry = EntryTemplate(try entry(from: draft))
        guard let old = ledger.repeats.first(where: { $0.id == draft.id }), let terms = draft.repeats else { throw StoreError.cannotRepeat }
        return old.changed(to: entry, terms, today: today)
    }

    /// What it added stays.
    public func stopRepeat(_ id: UUID) throws { try change { try remove(RepeatRecord.self, where: #Predicate { $0.id == id }) } }

    /// Ask before a change. It brings back the repeat as it was, or removes it if there was none.
    public func undo(ofRepeat id: UUID) -> @MainActor () throws -> Void {
        guard let rule = ledger.repeats.first(where: { $0.id == id }) else { return { try self.stopRepeat(id) } }
        return {
            try self.save(rule)
            self.addWhatIsDue(tells: false)
        }
    }

    private func put(_ rule: RepeatRule) throws {
        let id = rule.id
        if let record = try record(RepeatRecord.self, where: #Predicate { $0.id == id }) { record.update(rule) } else { context.insert(RepeatRecord(rule)) }
    }

    // MARK: Stars

    /// The star that adds exactly this entry again.
    public func star(for entry: LedgerEntry) -> Star? {
        let entry = EntryTemplate(entry)
        return stars.first { $0.entry == entry }
    }

    public func star(_ entry: EntryTemplate) throws {
        guard !stars.contains(where: { $0.entry == entry }) else { return }
        try save(Star(addedAt: now(), entry: entry))
    }

    /// Also puts back one that was removed, in its old place.
    public func save(_ star: Star) throws {
        try requireAccounts(star.entry.accountID, star.entry.toAccountID)
        try change { context.insert(StarRecord(star)) }
    }

    public func unstar(_ id: UUID) throws { try change { try remove(StarRecord.self, where: #Predicate { $0.id == id }) } }

    // MARK: Import

    /// Entries that came from Money Manager, with the instalments the app added to an imported EMI since.
    private var importedIDs: Set<UUID> {
        let plans = Set(ledger.plans.filter(\.isImported).map(\.id))
        return Set(ledger.entries.filter { $0.isImported || $0.emi.map { plans.contains($0.planID) } ?? false }.map(\.id))
    }

    public var importedCount: Int { importedIDs.count }

    /// Saves an import. All of it, or nothing.
    public func apply(_ changes: ImportChanges) throws {
        try change(entries: .edited(put: changes.entries, removed: changes.removed)) {
            let nextAccount = try nextOrder(), nextCategory = (try context.fetch(FetchDescriptor<CategoryRecord>()).map(\.order).max() ?? -1) + 1
            for (order, account) in changes.accounts.enumerated() { context.insert(AccountRecord(account, order: nextAccount + order)) }
            for (order, category) in changes.categories.enumerated() { context.insert(CategoryRecord(category, order: nextCategory + order)) }
            for plan in changes.plans { context.insert(EMIPlanRecord(plan)) }
            for entry in changes.entries { context.insert(EntryRecord(entry)) }
            try removeActivity(changes.removed)
        }
        addWhatIsDue(tells: false)
    }

    /// Takes out what was imported. Accounts, categories, confirmed balances and everything added in the app stay.
    public func removeImported() throws {
        let gone = importedIDs.union(ledger.plans.filter(\.isImported).map(\.id))
        try change(entries: .edited(put: [], removed: gone)) { try removeActivity(gone) }
    }

    /// Looks through them once, because asking for thousands one by one is slow.
    private func removeActivity(_ ids: Set<UUID>) throws {
        guard !ids.isEmpty else { return }
        for record in try context.fetch(FetchDescriptor<EntryRecord>()) where ids.contains(record.id) { context.delete(record) }
        for record in try context.fetch(FetchDescriptor<EMIPlanRecord>()) where ids.contains(record.id) { context.delete(record) }
    }

    // MARK: Backup

    /// Nothing worth a backup.
    public var isEmpty: Bool {
        ledger.accounts.isEmpty && ledger.entries.isEmpty && categories.all.isEmpty && budgets.all.isEmpty && noSpendDays.isEmpty
    }

    /// Everything stored now. The order is always the same, so two backups of the same data are equal.
    public func backup() -> Backup {
        Backup(madeAt: now(), accounts: ledger.accounts, groups: ledger.groups.sorted { ($0.name, $0.id) < ($1.name, $1.id) },
               checkpoints: ledger.checkpoints.sorted { ($0.at, $0.id) < ($1.at, $1.id) }, corrections: corrections,
               entries: ledger.entries.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }, categories: categories.all,
               plans: ledger.plans.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) },
               billAnswers: ledger.billAnswers.sorted { ($0.month, $0.id) < ($1.month, $1.id) },
               repeats: ledger.repeats.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }, stars: stars, budgets: budgets.all, noSpendDays: noSpendDays.sorted(),
               rewards: seenRewards.sorted { $0.key < $1.key }.map { Backup.Reward(days: $0.key, streakStart: $0.value) })
    }

    /// Replaces everything with what is in the backup.
    public func restore(_ backup: Backup) throws {
        try change(entries: .reread) {
            try removeAll(AccountRecord.self)
            try removeAll(LimitGroupRecord.self)
            try removeAll(CheckpointRecord.self)
            try removeAll(EntryRecord.self)
            try removeAll(EMIPlanRecord.self)
            try removeAll(BillRecord.self)
            try removeAll(RepeatRecord.self)
            try removeAll(StarRecord.self)
            try removeAll(CategoryRecord.self)
            try removeAll(BudgetRecord.self)
            try removeAll(NoSpendRecord.self)
            try removeAll(RewardRecord.self)

            for (order, account) in backup.accounts.enumerated() {
                let record = AccountRecord(account, order: order)
                record.limitGroupID = account.limitGroupID
                context.insert(record)
            }
            for group in backup.groups { context.insert(LimitGroupRecord(group)) }
            for checkpoint in backup.checkpoints {
                let record = CheckpointRecord(checkpoint)
                record.correction = backup.corrections[checkpoint.id]?.paise
                context.insert(record)
            }
            for entry in backup.entries { context.insert(EntryRecord(entry)) }
            for plan in backup.plans { context.insert(EMIPlanRecord(plan)) }
            for answer in backup.billAnswers { context.insert(BillRecord(answer)) }
            for rule in backup.repeats { context.insert(RepeatRecord(rule)) }
            for star in backup.stars { context.insert(StarRecord(star)) }
            for (order, category) in backup.categories.enumerated() { context.insert(CategoryRecord(category, order: order)) }
            for budget in backup.budgets { context.insert(BudgetRecord(budget)) }
            for day in backup.noSpendDays { context.insert(NoSpendRecord(day)) }
            for reward in backup.rewards { context.insert(RewardRecord(days: reward.days, streakStart: reward.streakStart)) }
        }
        addWhatIsDue(tells: false)
    }

    private func removeAll<Record: PersistentModel>(_ type: Record.Type) throws { try remove(type, where: #Predicate { _ in true }) }

    // MARK: Saving

    /// What a change does to the entries, so thousands of them aren't read again after every save.
    private enum EntryChange { case same, reread, edited(put: [LedgerEntry], removed: Set<UUID>) }

    /// All of `work` is saved, or none of it.
    private func change(entries: EntryChange = .same, _ work: () throws -> Void) throws {
        do {
            try work()
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        changes += 1
        try reload(entries: entries)
    }

    private func reload(entries: EntryChange) throws {
        let checkpoints = try context.fetch(FetchDescriptor<CheckpointRecord>())
        corrections = Dictionary(checkpoints.compactMap { record in record.correction.map { (record.id, Money(paise: $0)) } }, uniquingKeysWith: { a, _ in a })
        ledger = try readLedger(entries: entries)
        categories = CategoryTree(try context.fetch(FetchDescriptor<CategoryRecord>(sortBy: [SortDescriptor(\.order), SortDescriptor(\.name)])).map(\.value))
        budgets = BudgetPlan(try context.fetch(FetchDescriptor<BudgetRecord>()).map(\.value))
        stars = try context.fetch(FetchDescriptor<StarRecord>(sortBy: [SortDescriptor(\.addedAt)])).map(\.value)
        noSpendDays = Set(try context.fetch(FetchDescriptor<NoSpendRecord>()).map { Day(stored: $0.day) })
        seenRewards = Dictionary(try context.fetch(FetchDescriptor<RewardRecord>()).map { ($0.days, Day(stored: $0.streakStart)) }, uniquingKeysWith: max)
    }

    private func readLedger(entries change: EntryChange) throws -> Ledger {
        let entries = switch change {
        case .same: ledger.entries
        case .reread: try context.fetch(FetchDescriptor<EntryRecord>()).map(\.value)
        case .edited(let new, let removed): ledger.entries.filter { [gone = removed.union(new.map(\.id))] in !gone.contains($0.id) } + new
        }
        return Ledger(accounts: try context.fetch(FetchDescriptor<AccountRecord>(sortBy: [SortDescriptor(\.order), SortDescriptor(\.name)])).map(\.value),
               groups: try context.fetch(FetchDescriptor<LimitGroupRecord>(sortBy: [SortDescriptor(\.name)])).map(\.value),
               entries: entries,
               checkpoints: try context.fetch(FetchDescriptor<CheckpointRecord>()).compactMap(\.value),
               plans: try context.fetch(FetchDescriptor<EMIPlanRecord>(sortBy: [SortDescriptor(\.createdAt)])).map(\.value),
               billAnswers: try context.fetch(FetchDescriptor<BillRecord>()).map(\.value),
               repeats: try context.fetch(FetchDescriptor<RepeatRecord>(sortBy: [SortDescriptor(\.createdAt)])).compactMap(\.value))
    }

    private func nextOrder() throws -> Int {
        (try context.fetch(FetchDescriptor<AccountRecord>()).map(\.order).max() ?? -1) + 1
    }

    /// One by one, because SwiftData's bulk delete can't be rolled back.
    private func remove<Record: PersistentModel>(_ type: Record.Type, where predicate: Predicate<Record>) throws {
        for record in try context.fetch(FetchDescriptor(predicate: predicate)) { context.delete(record) }
    }

    private func record<Record: PersistentModel>(_ type: Record.Type, where predicate: Predicate<Record>) throws -> Record? {
        try context.fetch(FetchDescriptor(predicate: predicate)).first
    }
}
