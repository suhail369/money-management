import Foundation
import MoneyCore

public enum StoreError: LocalizedError, Equatable {
    case nameMissing, limitNameMissing, nameTaken, typeFixed, availableLimitNeeded, limitMissing, hasEntries, amountMissing, sameAccount
    case accountMissing, categoryNotAllowed
    case categoryNameTaken, parentNotAllowed, categoryInUse
    case cardNeeded, monthsMissing, instalmentsTooLow, firstInstalmentTooEarly
    case billDaysMissing
    case hasRepeats, categoryRepeats, cannotRepeat, lastTooEarly, subscriptionGone
    case accountGone, changedSince, importOutdated, loanTypeFixed

    public var errorDescription: String? {
        switch self {
        case .nameMissing: "Enter a name."
        case .limitNameMissing: "Give the shared limit a name."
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
        case .lastTooEarly: "The last one can't be before the next one."
        case .subscriptionGone: "This subscription isn't there any more."
        case .accountGone: "Its account was deleted, so it can't come back."
        case .changedSince: "Something else was changed since, so this can't be undone."
        case .loanTypeFixed: "This loan has details or payments, so it stays a loan. Add a new account instead."
        case .importOutdated: "An account was deleted meanwhile. Choose the file again."
        }
    }
}

/// Where a card's limit comes from.
public enum LimitChoice: Hashable, Sendable {
    case unchanged, own
    /// `with` are the other cards on it. Nil leaves those as they are.
    case shared(LimitGroup, with: Set<UUID>? = nil)
}

// MARK: - What each event does

extension MoneyState {
    /// What is stored after this event. Throws when a rule doesn't allow it.
    /// It reads no clock, file or database and makes no ID, so the same event at the same moment always gives the same result.
    func after(_ event: StoreEvent, at moment: Moment) throws -> MoneyState {
        var new = self
        try new.take(event, moment)
        new.addWhatIsDue(on: moment.today)
        new.tidy()
        return new
    }

    private mutating func take(_ event: StoreEvent, _ moment: Moment) throws {
        switch event {
        case .accountSaved(let account, let figure, let limit): try save(account, figure: figure, limit: limit, moment)
        case .accountHidden(let id, let isHidden): changeAccount(id) { $0.isHidden = isHidden }
        case .accountsOffHome(let ids, let isOffHome): for id in ids { changeAccount(id) { $0.isOffHome = isOffHome } }
        case .accountsReordered(let ids):
            let place = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            accounts = accounts.enumerated().sorted { a, b in
                (place[a.element.id] ?? ids.count + a.offset) < (place[b.element.id] ?? ids.count + b.offset)
            }.map(\.element)
        case .accountDeleted(let id, let removal): try deleteAccount(id, removal)
        case .limitShared(let group, let cardIDs, let available):
            share(cardIDs.isEmpty ? group : try checked(group, available: available), cardIDs: cardIDs, available: available, moment)
        case .figureConfirmed(let target, let amount, let pending, let hasInterest): try confirm(target, amount, pending: pending, hasInterest: hasInterest, moment)

        case .billDaysSet(let cardID, let statement, let due):
            changeAccount(cardID) { $0.billDays = BillDays(statement: statement, due: due, since: $0.billDays?.since ?? moment.today) }
        case .billDaysRemoved(let cardID): changeAccount(cardID) { $0.billDays = nil }
        case .billAnswered(let answer): try save(answer)
        case .billAnswerRemoved(let id): billAnswers.removeAll { $0.id == id }
        case .billPaid(let payment, let bill):
            try save([payment])
            if var answer = bill?.currentAnswer {
                answer.isPaid = true
                try save(answer)
            }

        case .loanSaved(let loan):
            let loan = try loan.checked()
            guard accounts.contains(where: { $0.id == loan.id && $0.group == .loan }) else { throw StoreError.accountGone }
            loans.put([loan])
            if let place = repeats.firstIndex(where: { $0.id == loan.emiRuleID && $0.entry.toAccountID == loan.id }) { repeats[place].entry.amount = loan.emi }
        case .loanRemoved(let id): loans.removeAll { $0.id == id }

        case .categorySaved(let category): try save(category)
        case .categoriesReordered(let ids):
            // They change places with each other, and the others keep theirs.
            let places = categories.indices.filter { ids.contains(categories[$0].id) }, tree = CategoryTree(categories)
            for (place, category) in zip(places, ids.compactMap { tree[$0] }) { categories[place] = category }
        case .categoryDeleted(let id): try deleteCategory(id)
        case .categoriesStarted(let starters): if categories.isEmpty { categories = starters }
        case .budgetsSet(let amounts): try setBudgets(amounts, from: moment.today.inMonth)

        case .noSpendAnswered(let days, let isNoSpend):
            noSpendDays = Array(isNoSpend ? Set(noSpendDays).union(days.filter { $0 <= moment.today }) : Set(noSpendDays).subtracting(days))
        case .rewardsSeen:
            // Every reward the streak reached counts as celebrated, so a small one doesn't follow a big one.
            let streak = StreakReport(ledger: ledger, categories: CategoryTree(categories), answers: Set(noSpendDays), today: moment.today)
            guard let start = streak.start else { return }
            rewards = rewards.filter { !streak.reached.contains($0.days) } + streak.reached.map { Reward(days: $0, streakStart: start) }

        case .entriesSaved(let entries): try save(entries)
        case .planSaved(let plan, let instalments): try save(plan, with: instalments, on: moment.today)
        case .entryDeleted(let id, let stopsRepeat):
            if let link = entries.first(where: { $0.id == id })?.emi { setSkipped(link, true) }
            plans.removeAll { $0.id == id }
            entries.removeAll { $0.id == id || $0.emi?.planID == id }
            if stopsRepeat { repeats.removeAll { $0.id == id } }
        case .photoRemoved(let photoID, let entryID):
            if let place = plans.firstIndex(where: { $0.id == entryID }) { plans[place].photoIDs.removeAll { $0 == photoID } }
            if let place = entries.firstIndex(where: { $0.id == entryID }) { entries[place].photoIDs.removeAll { $0 == photoID } }
        case .entryRepeats(let entry, let terms):
            guard entry.kind != .refund, entry.emi == nil else { throw StoreError.cannotRepeat }
            let entry = try fitting(entry)
            let rule = RepeatRule(repeating: entry, terms, today: moment.today)
            guard !rule.hasEnded else { throw StoreError.lastTooEarly }
            entries.put([entry])
            repeats.put([rule])
        case .repeatSaved(var rule):
            guard rule.entry.kind != .refund else { throw StoreError.cannotRepeat }
            try requireAccounts(rule.entry.accountID, rule.entry.toAccountID)
            rule.entry.categoryID = existing(rule.entry.categoryID)
            if rule.entry.kind == .expense { rule.entry.toAccountID = existingLoan(rule.entry.toAccountID) }
            if rule.entry.kind != .expense || rule.entry.toAccountID != nil { rule.subscription = nil }
            // A subscription goes on until it is cancelled, and an EMI until the loan is paid off.
            if rule.subscription != nil || rule.entry.toAccountID.map(Loan.emiRuleID(of:)) == rule.id { rule.last = nil }
            guard !rule.hasEnded else { throw StoreError.lastTooEarly }
            // Only a subscription can be free for a while.
            guard rule.entry.amount > .zero || rule.subscription != nil else { throw StoreError.amountMissing }
            // The EMI can also be changed where repeating entries are.
            if rule.entry.kind == .expense, let place = loans.firstIndex(where: { $0.emiRuleID == rule.id && $0.id == rule.entry.toAccountID }) {
                loans[place].emi = rule.entry.amount
                if rule.frequency == .monthly { loans[place].emiDay = rule.start.day }
            }
            pastSubscriptions.removeAll { $0.id == rule.id }
            repeats.put([rule])
        case .repeatStopped(let id): repeats.removeAll { $0.id == id }
        case .subscriptionCancelled(let id):
            guard let past = repeats.first(where: { $0.id == id })?.cancelled(on: moment.today) else { throw StoreError.subscriptionGone }
            repeats.removeAll { $0.id == id }
            pastSubscriptions.put([past])
        case .pastSubscriptionSaved(let past):
            var past = try past.checked()
            if !accounts.contains(where: { $0.id == past.accountID }) { past.accountID = nil }
            past.categoryID = existing(past.categoryID)
            repeats.removeAll { $0.id == past.id }
            pastSubscriptions.put([past])
        case .pastSubscriptionRemoved(let id): pastSubscriptions.removeAll { $0.id == id }
        case .starSaved(let star):
            try requireAccounts(star.entry.accountID, star.entry.toAccountID)
            stars.put([star])
        case .starRemoved(let id): stars.removeAll { $0.id == id }

        case .imported(let changes): try bringIn(changes)
        case .importRemoved:
            let gone = importedIDs
            entries.removeAll { gone.contains($0.id) }
            plans.removeAll(where: \.isImported)
        case .restored(let state): self = state
        case .dayCame: break
        }
    }

    /// The EMI instalments and repeating entries that came due.
    private mutating func addWhatIsDue(on today: Day) {
        let instalments = plans.flatMap { $0.missingEntries(posted: entries, through: today) }
        if !instalments.isEmpty { entries.put(instalments) }
        if repeats.contains(where: { $0.next <= today }) {
            let due = ledger.dueRepeats(on: today)
            entries.put(due.entries)
            repeats.put(due.rules)
        }
        // What it added stays.
        repeats.removeAll(where: \.hasEnded)
    }

    // MARK: Accounts and cards

    private mutating func changeAccount(_ id: UUID, _ change: (inout Account) -> Void) {
        if let place = accounts.firstIndex(where: { $0.id == id }) { change(&accounts[place]) }
    }

    private mutating func save(_ account: Account, figure: Money?, limit: LimitChoice, _ moment: Moment) throws {
        var account = account
        account.name = account.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !account.name.isEmpty else { throw StoreError.nameMissing }
        guard !accounts.contains(where: { $0.id != account.id && $0.name.caseInsensitiveCompare(account.name) == .orderedSame }) else { throw StoreError.nameTaken }
        let old = accounts.first { $0.id == account.id }
        if let old {
            guard (old.group == .creditCard) == (account.group == .creditCard) else { throw StoreError.typeFixed }
            let isPaid = { (entry: EntryTemplate) in entry.kind == .expense && entry.toAccountID == old.id }
            if old.group == .loan, account.group != .loan, loans.contains(where: { $0.id == old.id }) || entries.contains(where: { $0.paysLoan && $0.toAccountID == old.id })
                || repeats.contains(where: { isPaid($0.entry) }) || stars.contains(where: { isPaid($0.entry) }) { throw StoreError.loanTypeFixed }
        }
        account.billDays?.since = old?.billDays?.since ?? moment.today
        // Sharing a limit is changed only through `limit`.
        account.limitGroupID = limit == .own ? nil : old?.limitGroupID

        if case .shared(let group, let others) = limit {
            let group = try checked(group, available: figure)
            accounts.put([account])
            let members = accounts.filter { $0.group == .creditCard && (others?.contains($0.id) ?? ($0.limitGroupID == group.id)) }
            return share(group, cardIDs: Set(members.map(\.id)).union([account.id]), available: figure, moment)
        }
        if account.group == .creditCard, limit == .own || old?.limitGroupID == nil {
            if figure != nil, account.creditLimit <= .zero { throw StoreError.limitMissing }
            if let old, old.creditLimit != account.creditLimit, figure == nil, isConfirmed(.account(account.id)) { throw StoreError.availableLimitNeeded }
        }
        accounts.put([account])
        if let figure { addCheckpoint(.account(account.id), figure, moment) }
        removeEmptyGroups()
    }

    private func isConfirmed(_ target: Checkpoint.Target) -> Bool { checkpoints.contains { $0.target == target } }

    private mutating func deleteAccount(_ id: UUID, _ removal: AccountRemoval?) throws {
        let ledger = ledger
        if removal == nil {
            guard !ledger.hasEntries(on: id) else { throw StoreError.hasEntries }
            guard !ledger.hasRepeats(on: id) else { throw StoreError.hasRepeats }
        }
        var place: UUID?
        if case .movingEntries(let other) = removal {
            guard ledger.placesToMove(from: id).contains(where: { $0.id == other }) else { throw StoreError.accountMissing }
            place = other
        }
        let left = ledger.removing(id, removal ?? .withEntries)
        (accounts, groups, checkpoints, entries, plans) = (left.accounts, left.groups, left.checkpoints, left.entries, left.plans)
        (billAnswers, repeats, loans) = (left.billAnswers, left.repeats, left.loans)
        stars = stars.compactMap { $0.moved(from: id, to: place) }
        for index in pastSubscriptions.indices where pastSubscriptions[index].accountID == id { pastSubscriptions[index].accountID = place }
    }

    private func checked(_ group: LimitGroup, available: Money?) throws -> LimitGroup {
        var group = group
        group.name = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !group.name.isEmpty else { throw StoreError.limitNameMissing }
        guard group.limit > .zero else { throw StoreError.limitMissing }
        if let old = groups.first(where: { $0.id == group.id }), old.limit != group.limit, available == nil, isConfirmed(.limitGroup(group.id)) {
            throw StoreError.availableLimitNeeded
        }
        return group
    }

    /// Makes exactly these cards share the limit.
    private mutating func share(_ group: LimitGroup, cardIDs: Set<UUID>, available: Money?, _ moment: Moment) {
        groups.put([group])
        for place in accounts.indices {
            if cardIDs.contains(accounts[place].id) {
                accounts[place].limitGroupID = group.id
            } else if accounts[place].limitGroupID == group.id {
                accounts[place].limitGroupID = nil
            }
        }
        if let available, !cardIDs.isEmpty { addCheckpoint(.limitGroup(group.id), available, moment) }
        removeEmptyGroups()
    }

    private mutating func removeEmptyGroups() {
        let used = Set(accounts.compactMap(\.limitGroupID)), empty = groups.map(\.id).filter { !used.contains($0) }
        guard !empty.isEmpty else { return }
        groups.removeAll { empty.contains($0.id) }
        checkpoints.removeAll { checkpoint in empty.contains { checkpoint.target == .limitGroup($0) } }
    }

    @discardableResult
    private mutating func addCheckpoint(_ target: Checkpoint.Target, _ amount: Money, _ moment: Moment) -> Checkpoint {
        // The newest figure must win even if the phone's clock was moved back.
        let earliest = checkpoints.filter { $0.target == target }.map(\.at).max()?.addingTimeInterval(0.001) ?? .distantPast
        let checkpoint = Checkpoint(id: moment.id, target: target, day: moment.today, at: max(moment.now, earliest), amount: amount)
        checkpoints.append(checkpoint)
        return checkpoint
    }

    private mutating func confirm(_ target: Checkpoint.Target, _ amount: Money, pending: Set<ReviewItem.ID>, hasInterest: Bool?, _ moment: Moment) throws {
        switch target {
        case .account(let id), .cardOwed(let id): try requireAccounts(id)
        case .limitGroup(let id): guard groups.contains(where: { $0.id == id }) else { throw StoreError.accountGone }
        }
        let loan = loans.firstIndex { target == .account($0.id) }
        // Around the end of a month either figure can have the interest in it or not. A day later both have.
        let day = loan != nil && Loan.asksAboutInterest(on: moment.today) ? moment.today.adding(days: 1) : moment.today
        let expected = ledger.figure(for: target, on: day), checkpoint = addCheckpoint(target, amount, moment)
        if let loan, let hasInterest { loans[loan].interestAnswer = InclusionChoice(checkpointID: checkpoint.id, isIncluded: hasInterest) }
        if !pending.isEmpty {
            let isOut = InclusionChoice(checkpointID: checkpoint.id, isIncluded: false), ids = Set(pending.map(\.entryID))
            for place in entries.indices where ids.contains(entries[place].id) {
                if pending.contains(ReviewItem.ID(entryID: entries[place].id, side: .from)) { entries[place].fromChoice = isOut }
                if pending.contains(ReviewItem.ID(entryID: entries[place].id, side: .to)) { entries[place].toChoice = isOut }
            }
            for place in plans.indices where ids.contains(plans[place].id) { plans[place].choice = isOut }
        }
        guard let expected else { return }
        corrections[checkpoint.id] = (ledger.figure(for: target, on: day) ?? amount) - expected
    }

    private mutating func save(_ answer: BillAnswer) throws {
        try requireAccounts(answer.cardID)
        billAnswers.put([answer])
    }

    // MARK: Categories and budgets

    /// A new or moved one goes last. Its kind is fixed once saved, and a sub-category has its parent's.
    private mutating func save(_ category: MoneyCategory) throws {
        var category = category
        let typed = Emoji.split(category.name)
        if category.emoji.isEmpty { category.emoji = typed.emoji }
        category.name = category.emoji == typed.emoji ? typed.name : category.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !category.name.isEmpty else { throw StoreError.nameMissing }

        let tree = CategoryTree(categories), old = tree[category.id]
        if let old { category.kind = old.kind }
        if let parentID = category.parentID {
            guard let parent = tree[parentID], parent.parentID == nil, parentID != category.id,
                  tree.subcategories(of: category.id).isEmpty, old == nil || parent.kind == category.kind else { throw StoreError.parentNotAllowed }
            category.kind = parent.kind
        }
        guard !categories.contains(where: {
            $0.id != category.id && $0.kind == category.kind && $0.parentID == category.parentID && $0.name.caseInsensitiveCompare(category.name) == .orderedSame
        }) else { throw StoreError.categoryNameTaken }

        if let old, old.parentID != category.parentID { categories.removeAll { $0.id == category.id } }
        categories.put([category])
    }

    private mutating func deleteCategory(_ id: UUID) throws {
        let ids = CategoryTree(categories).idsInside(id), ledger = ledger
        guard !ledger.hasEntries(in: ids) else { throw StoreError.categoryInUse }
        guard !ledger.hasRepeats(in: ids) else { throw StoreError.categoryRepeats }
        categories.removeAll { ids.contains($0.id) }
        budgets.removeAll { $0.categoryID.map(ids.contains) ?? false }
        for index in pastSubscriptions.indices { pastSubscriptions[index].categoryID = existing(pastSubscriptions[index].categoryID) }
    }

    /// No amount removes the budget. Earlier months keep the one they had.
    private mutating func setBudgets(_ amounts: [UUID?: Money?], from month: Month) throws {
        for (categoryID, amount) in amounts {
            if let categoryID, categories.first(where: { $0.id == categoryID })?.kind != .expense { throw StoreError.categoryNotAllowed }
            if let amount, amount <= .zero { throw StoreError.amountMissing }
        }
        for (categoryID, amount) in amounts {
            budgets.removeAll { $0.categoryID == categoryID && $0.from == month }
            budgets.append(Budget(categoryID, from: month, amount: amount ?? .zero))
        }
    }

    // MARK: Entries

    /// Adds them, or replaces the ones they were made from. Also puts back those that were deleted or changed.
    private mutating func save(_ new: [LedgerEntry]) throws {
        let new = try new.map(fitting), ids = Set(new.map(\.id))
        // Saved as a normal purchase again, so its EMI goes.
        let gone = Set(plans.map(\.id)).intersection(ids)
        if !gone.isEmpty {
            plans.removeAll { gone.contains($0.id) }
            entries.removeAll { $0.emi.map { gone.contains($0.planID) } ?? false }
        }
        entries.put(new)
        for link in new.compactMap(\.emi) { setSkipped(link, false) }
    }

    /// Adds something bought on EMI, or replaces the EMI or purchase it was made from. Its instalments up to today are entries.
    private mutating func save(_ plan: EMIPlan, with instalments: [LedgerEntry], on today: Day) throws {
        try requireAccounts(plan.cardID)
        var plan = plan
        plan.categoryID = existing(plan.categoryID)
        // One on an account that is gone is made again, on the card.
        let old = instalments.filter { entry in accounts.contains { $0.id == entry.accountID } }.map { entry in
            var entry = entry
            entry.categoryID = existing(entry.categoryID)
            return entry
        }
        plans.put([plan])
        entries.removeAll { $0.id == plan.id || $0.emi?.planID == plan.id }
        // One that came back alone earlier has no link to its EMI any more, but still the same ID.
        entries.put(old + plan.missingEntries(posted: old, through: today))
    }

    /// What Undo brings back can be older than a deleted account or category. Without its account it can't come back,
    /// because nothing could be backed up any more. Without its category or its EMI it can.
    private func fitting(_ entry: LedgerEntry) throws -> LedgerEntry {
        try requireAccounts(entry.accountID, entry.toAccountID)
        var entry = entry
        entry.categoryID = existing(entry.categoryID)
        if entry.kind == .expense { entry.toAccountID = existingLoan(entry.toAccountID) }
        if let link = entry.emi, !plans.contains(where: { $0.id == link.planID }) { entry.emi = nil }
        return entry
    }

    private func requireAccounts(_ ids: UUID?...) throws {
        guard ids.allSatisfy({ id in id == nil || accounts.contains { $0.id == id } }) else { throw StoreError.accountGone }
    }

    /// Only a loan can be paid off. Anything else would get the money as well.
    private func existingLoan(_ accountID: UUID?) -> UUID? { accounts.contains { $0.id == accountID && $0.group == .loan } ? accountID : nil }

    private func existing(_ categoryID: UUID?) -> UUID? { categories.contains { $0.id == categoryID } ? categoryID : nil }

    /// A deleted instalment would be added again otherwise.
    private mutating func setSkipped(_ link: EMILink, _ isSkipped: Bool) {
        guard let place = plans.firstIndex(where: { $0.id == link.planID }) else { return }
        if isSkipped { plans[place].skipped.insert(link.number) } else { plans[place].skipped.remove(link.number) }
    }

    // MARK: Import

    /// Entries that came from Money Manager, with the instalments the app added to an imported EMI since.
    var importedIDs: Set<UUID> {
        let plans = Set(plans.filter(\.isImported).map(\.id))
        return Set(entries.filter { $0.isImported || $0.emi.map { plans.contains($0.planID) } ?? false }.map(\.id))
    }

    private mutating func bringIn(_ changes: ImportChanges) throws {
        accounts.put(changes.accounts)
        categories.put(changes.categories)
        entries.removeAll { changes.removed.contains($0.id) }
        plans.removeAll { changes.removed.contains($0.id) }
        // The file may have been open for a while.
        let known = Set(accounts.map(\.id))
        guard changes.entries.allSatisfy({ known.contains($0.accountID) }), changes.plans.allSatisfy({ known.contains($0.cardID) }) else { throw StoreError.importOutdated }
        plans.put(changes.plans)
        entries.put(changes.entries)
    }
}

// MARK: - What is in use

extension Ledger {
    // Not what pays off a loan: there is nothing to decide about it when the loan is deleted.
    func hasEntries(on accountID: UUID) -> Bool { activity.contains { $0.uses(accountID) && !($0.paysLoan && $0.toAccountID == accountID) } }
    func hasRepeats(on accountID: UUID) -> Bool { repeats.contains { $0.entry.uses(accountID) && !($0.entry.paysLoan && $0.entry.toAccountID == accountID) } }
    func hasEntries(in categoryIDs: Set<UUID>) -> Bool { activity.contains { $0.categoryID.map(categoryIDs.contains) ?? false } }
    func hasRepeats(in categoryIDs: Set<UUID>) -> Bool { repeats.contains { $0.entry.categoryID.map(categoryIDs.contains) ?? false } }
}

extension CategoryTree {
    /// A category and those inside it.
    func idsInside(_ id: UUID) -> Set<UUID> { Set(subcategories(of: id).map(\.id)).union([id]) }
}
