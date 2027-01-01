import Foundation
import MoneyCore
import SwiftData

/// The database on this iPhone. It only reads and writes; `StoreRules` decides what is stored.
@MainActor final class Database {
    private let context: ModelContext
    /// Tests use one that fails, as with a full disk or when the app is killed.
    private let commit: (ModelContext) throws -> Void

    init(_ container: ModelContainer, commit: @escaping (ModelContext) throws -> Void = { try $0.save() }) {
        self.commit = commit
        context = ModelContext(container)
        context.autosaveEnabled = false
    }

    // MARK: Reading

    func load() throws -> MoneyState {
        var state = MoneyState()
        state.accounts = try context.fetch(FetchDescriptor<AccountRecord>(sortBy: [SortDescriptor(\.order), SortDescriptor(\.name)])).map(\.value)
        state.groups = try all(LimitGroupRecord.self).map(\.value)
        let figures = try all(CheckpointRecord.self).compactMap(\.value)
        state.checkpoints = figures.map(\.checkpoint)
        state.corrections = Dictionary(figures.compactMap { figure in figure.correction.map { (figure.id, $0) } }, uniquingKeysWith: { first, _ in first })
        state.entries = try all(EntryRecord.self).map(\.value)
        state.categories = try context.fetch(FetchDescriptor<CategoryRecord>(sortBy: [SortDescriptor(\.order), SortDescriptor(\.name)])).map(\.value)
        state.plans = try all(EMIPlanRecord.self).map(\.value)
        state.billAnswers = try all(BillRecord.self).map(\.value)
        state.repeats = try all(RepeatRecord.self).compactMap(\.value)
        state.loans = try all(LoanRecord.self).compactMap(\.value)
        state.pastSubscriptions = try all(PastSubscriptionRecord.self).compactMap(\.value)
        state.stars = try all(StarRecord.self).map(\.value)
        state.budgets = try all(BudgetRecord.self).map(\.value)
        state.noSpendDays = Array(Set(try all(NoSpendRecord.self).map { Day(stored: $0.day) }))
        state.rewards = Dictionary(try all(RewardRecord.self).map { ($0.days, Day(stored: $0.streakStart)) }, uniquingKeysWith: max)
            .map { MoneyState.Reward(days: $0.key, streakStart: $0.value) }
        state.tidy()
        return state
    }

    private func all<Record: PersistentModel>(_ type: Record.Type) throws -> [Record] { try context.fetch(FetchDescriptor<Record>()) }

    // MARK: Writing

    /// All of it is saved, or none of it. `isWhole` replaces everything, also what this version of the app can't read.
    func save(_ new: MoneyState, over old: MoneyState, isWhole: Bool) throws {
        do {
            if isWhole { try removeEverything() }
            let old = isWhole ? MoneyState() : old
            try write(AccountRecord.self, new.accounts, over: old.accounts)
            try write(LimitGroupRecord.self, new.groups, over: old.groups)
            try write(CheckpointRecord.self, new.confirmations, over: old.confirmations)
            try write(EntryRecord.self, new.entries, over: old.entries)
            try write(CategoryRecord.self, new.categories, over: old.categories)
            try write(EMIPlanRecord.self, new.plans, over: old.plans)
            try write(BillRecord.self, new.billAnswers, over: old.billAnswers)
            try write(RepeatRecord.self, new.repeats, over: old.repeats)
            try write(LoanRecord.self, new.loans, over: old.loans)
            try write(PastSubscriptionRecord.self, new.pastSubscriptions, over: old.pastSubscriptions)
            try write(StarRecord.self, new.stars, over: old.stars)
            try write(BudgetRecord.self, new.budgets, over: old.budgets)
            try write(NoSpendRecord.self, new.noSpendDays, over: old.noSpendDays)
            try write(RewardRecord.self, new.rewards, over: old.rewards)
            if new.accounts.map(\.id) != old.accounts.map(\.id) { try order(AccountRecord.self, new.accounts.map(\.id)) }
            if new.categories.map(\.id) != old.categories.map(\.id) { try order(CategoryRecord.self, new.categories.map(\.id)) }
            try commit(context)
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Writes only what differs, so one new entry doesn't touch the thousands that are there.
    private func write<Record: StoredRecord>(_ type: Record.Type, _ new: [Record.Value], over old: [Record.Value]) throws {
        guard new != old else { return }
        let before = Dictionary(old.map { (Record.key(of: $0), $0) }, uniquingKeysWith: { first, _ in first })
        var gone = Set(before.keys), changed: [Record.Key: Record.Value] = [:], added: [Record.Value] = []
        for value in new {
            let key = Record.key(of: value)
            gone.remove(key)
            guard let old = before[key] else {
                added.append(value)
                continue
            }
            if old != value { changed[key] = value }
        }
        for record in try records(type, gone.union(changed.keys)) {
            if let value = changed.removeValue(forKey: record.key) { record.update(value) } else if gone.contains(record.key) { context.delete(record) }
        }
        for value in added { context.insert(Record(value)) }
    }

    private func records<Record: StoredRecord>(_ type: Record.Type, _ keys: Set<Record.Key>) throws -> [Record] {
        // Asking for thousands one by one is slow.
        if keys.count > 40 { return try all(type).filter { keys.contains($0.key) } }
        return try keys.flatMap { try context.fetch(FetchDescriptor(predicate: Record.matching($0))) }
    }

    /// Changes as few places as it can.
    private func order<Record: OrderedRecord>(_ type: Record.Type, _ ids: [UUID]) throws {
        let records = Dictionary(try all(type).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var last = -1
        for record in ids.compactMap({ records[$0] }) {
            if record.order <= last { record.order = last + 1 }
            last = record.order
        }
    }

    private func removeEverything() throws {
        try removeAll(AccountRecord.self)
        try removeAll(LimitGroupRecord.self)
        try removeAll(CheckpointRecord.self)
        try removeAll(EntryRecord.self)
        try removeAll(CategoryRecord.self)
        try removeAll(EMIPlanRecord.self)
        try removeAll(BillRecord.self)
        try removeAll(RepeatRecord.self)
        try removeAll(LoanRecord.self)
        try removeAll(PastSubscriptionRecord.self)
        try removeAll(StarRecord.self)
        try removeAll(BudgetRecord.self)
        try removeAll(NoSpendRecord.self)
        try removeAll(RewardRecord.self)
    }

    /// One by one, because SwiftData's bulk delete can't be rolled back.
    private func removeAll<Record: PersistentModel>(_ type: Record.Type) throws { for record in try all(type) { context.delete(record) } }
}

extension MoneyState {
    fileprivate var confirmations: [Confirmation] { checkpoints.map { Confirmation(checkpoint: $0, correction: corrections[$0.id]) } }
}
