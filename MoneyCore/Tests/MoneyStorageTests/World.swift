import Foundation
import MoneyCore
import SwiftData
@testable import MoneyStorage

/// Random numbers and IDs that are the same every time for the same seed.
struct Seeded: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func id() -> UUID {
        let numbers = (next(), next())
        return withUnsafeBytes(of: numbers) { UUID(uuid: $0.load(as: uuid_t.self)) }
    }
}

extension Backup {
    /// The first thing of each kind that isn't the same, to see at once what went wrong.
    func differences(from other: Backup) -> String {
        func first<T: Hashable>(_ name: String, _ part: KeyPath<Backup, [T]>) -> String? {
            let (mine, theirs) = (self[keyPath: part], other[keyPath: part])
            guard mine != theirs else { return nil }
            let extra = mine.first { !theirs.contains($0) }, missing = theirs.first { !mine.contains($0) }
            return "\(name): \(extra.map { "\($0)" } ?? "-") instead of \(missing.map { "\($0)" } ?? "-, or only another order")"
        }
        let parts = [first("accounts", \.state.accounts), first("groups", \.state.groups), first("checkpoints", \.state.checkpoints), first("entries", \.state.entries), first("categories", \.state.categories),
                     first("plans", \.state.plans), first("bills", \.state.billAnswers), first("repeats", \.state.repeats), first("stars", \.state.stars), first("past subscriptions", \.state.pastSubscriptions), first("loans", \.state.loans), first("budgets", \.state.budgets),
                     first("no-spend days", \.state.noSpendDays), first("rewards", \.state.rewards), state.corrections == other.state.corrections ? nil : "corrections"]
        return parts.compactMap(\.self).joined(separator: "; ")
    }
}

/// A disk that fills up, and an app that is killed while it saves.
@MainActor final class Trouble {
    enum Kind: CaseIterable { case full, killedBefore, killedAfter }
    struct DiskFull: Error {}
    struct Killed: Error {}

    /// What happens to the next save.
    var next: Kind? { didSet { if next != nil { struck = nil } } }
    private(set) var struck: Kind?

    func commit(_ context: ModelContext) throws {
        defer { (struck, next) = (next, nil) }
        switch next {
        case nil: try context.save()
        case .full: throw DiskFull()
        case .killedBefore: throw Killed()
        case .killedAfter:
            try context.save()
            throw Killed()
        }
    }
}

/// Uses the store like a very busy person would: adds, changes and deletes anything, imports, lets days pass, kills the app, fills the disk,
/// restores old backups and taps Undo late. The seed decides everything, so a run that breaks a rule can be repeated exactly.
@MainActor final class World {
    enum Act: String, CaseIterable {
        case addAccount, changeAccount, hideAccount, takeOffHome, orderAccounts, deleteAccount, shareLimit, confirm
        case setBillDays, answerBill, payBill
        case addCategory, changeCategory, orderCategories, deleteCategory, setBudgets, answerNoSpend, seeRewards
        case addEntry, changeEntry, deleteEntry, buyOnEMI, addRepeating, changeRepeat, stopRepeat, subscribe, changeSubscription, cancelSubscription, savePast, deletePast, star, unstar
        case saveLoan, changeLoan, removeLoan, payLoan, changeLoanPayment
        case letTimePass, openAgain, keepBackup, restoreBackup, undo, bringIn, removeImport

        /// How often it happens, compared with the others.
        var weight: Int {
            switch self {
            case .addEntry: 25
            case .undo: 12
            case .deleteEntry, .letTimePass: 9
            case .changeEntry, .confirm, .deleteAccount, .addAccount: 7
            case .buyOnEMI, .payLoan: 5
            case .addRepeating, .subscribe, .payBill, .openAgain, .saveLoan: 4
            case .answerBill, .addCategory, .deleteCategory, .setBillDays, .changeAccount, .shareLimit: 3
            case .hideAccount, .takeOffHome, .orderAccounts, .changeCategory, .setBudgets, .answerNoSpend, .changeRepeat, .stopRepeat, .changeSubscription, .cancelSubscription, .savePast, .star, .keepBackup, .bringIn, .changeLoan, .changeLoanPayment: 2
            case .orderCategories, .seeRewards, .deletePast, .unstar, .restoreBackup, .removeImport, .removeLoan: 1
            }
        }
        static let all = allCases.flatMap { Array(repeating: $0, count: $0.weight) }
    }

    /// What Undo would do, and what must be there again when it is tapped right away.
    private struct Way { let back: Undo, before: Backup, step: Int }

    private(set) var store: MoneyStore
    private(set) var log: [String] = []
    /// Rules that were broken, with what led there.
    private(set) var broken: [String] = []
    private(set) var refused = 0
    private var random: Seeded
    /// The last few. The app offers only the newest, but an older one mustn't do harm either.
    private var ways: [Way] = []
    private var kept: Backup?
    private let seed: UInt64
    private let clock = Clock(Day(2026, 11, 1), hour: 9)
    private let container: ModelContainer
    private let trouble = Trouble()
    /// The ones the store asks for.
    private let ids: () -> UUID

    init(seed: UInt64) throws {
        (self.seed, random, container) = (seed, Seeded(seed), try MoneyStore.container(at: nil))
        var others = Seeded(~seed)
        ids = { others.id() }
        store = try Self.open(container, trouble, clock, ids)
        for (name, kind) in [("Food", CategoryKind.expense), ("Fun", .expense), ("Pay", .income)] { try store.save(MoneyCategory(id: random.id(), name: name, kind: kind)) }
    }

    private static func open(_ container: ModelContainer, _ trouble: Trouble, _ clock: Clock, _ ids: @escaping () -> UUID) throws -> MoneyStore {
        try MoneyStore(database: Database(container, commit: trouble.commit), photos: PhotoStore(container: container), now: { clock.now }, newID: ids)
    }

    /// Everything stored, without the moment it was read.
    var contents: Backup {
        var backup = store.backup()
        backup.madeAt = .distantPast
        return backup
    }

    func live(_ steps: Int) {
        for step in 1...steps where broken.isEmpty { self.step(step) }
    }

    // MARK: One step

    private func step(_ number: Int) {
        clock.now += Double(chance(1...90))
        // The app does this at midnight, and whenever it comes back to the front.
        if Day(clock.now) != store.today { store.refreshToday() }
        let act = Act.all.randomElement(using: &random)!, before = contents
        log.append(act.rawValue)
        // Not while something is brought back for a check, or while the app opens.
        let isTrouble = chance(1...30) == 1 && act != .openAgain
        if isTrouble { trouble.next = pick(Trouble.Kind.allCases) }
        do {
            if let back = try perform(act) { ways = ways.suffix(4) + [Way(back: back, before: before, step: log.count)] }
        } catch where error is StoreError || error is SubscriptionProblem || error is LoanProblem {
            refused += 1
            log[log.count - 1] += " (refused)"
            if contents != before { fail("something changed although it was refused", number, contents.differences(from: before)) }
        } catch is Trouble.DiskFull {
            log[log.count - 1] += " (disk full)"
            if contents != before { fail("something changed although it wasn't saved", number, contents.differences(from: before)) }
            checkStored(number)
        } catch is Trouble.Killed {
        } catch {
            fail("unexpected error: \(error)", number)
        }
        trouble.next = nil
        if isTrouble { getOver(number) }
        check(number)
    }

    private func getOver(_ step: Int) {
        switch trouble.struck {
        case nil: break
        // Adding what is due says nothing when it fails. It is added the next time the app is opened or used.
        case .full: store.refreshToday()
        case .killedBefore, .killedAfter:
            log[log.count - 1] += " (killed)"
            do { try openAgain() } catch { fail("the app didn't open after it was killed: \(error)", step) }
        }
    }

    private func fail(_ rule: String, _ step: Int, _ details: String = "") {
        broken.append("\(rule). Seed \(seed), step \(step), after \(log.suffix(12).joined(separator: ", ")). \(details)")
    }

    // MARK: Choosing

    private func chance(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &random) }
    private func coin() -> Bool { Bool.random(using: &random) }
    private func money(_ range: ClosedRange<Int>) -> Money { Money(rupees: Int64(chance(range))) }
    private func pick<T>(_ all: [T]) -> T? { all.randomElement(using: &random) }
    private func some<T>(_ all: [T]) -> [T] { all.filter { _ in coin() } }
    private var cards: [Account] { store.ledger.accounts.filter { $0.group == .creditCard } }

    private func draft(_ kind: EntryKind? = nil) -> EntryDraft {
        var draft = EntryDraft(id: random.id(), kind: kind ?? pick(EntryKind.allCases)!, day: store.today.adding(days: chance(-6...3)))
        fill(&draft)
        return draft
    }

    /// Now and then something that isn't allowed, such as no amount or twice the same account.
    private func fill(_ draft: inout EntryDraft) {
        draft.amount = Money(paise: Int64(chance(0...500_000)))
        (draft.accountID, draft.toAccountID) = (pick(store.ledger.accounts)?.id, pick(store.ledger.accounts)?.id)
        if draft.kind == .transfer { draft.fee = money(0...20) }
        draft.categoryID = coin() ? pick(store.categories.all.filter { $0.kind == draft.kind.categoryKind })?.id : nil
        draft.note = pick(["", "Tea", "Rent", "Lunch"])!
        (draft.isInFromFigure, draft.isInToFigure) = (coin(), coin())
    }

    // MARK: Acts

    /// Returns what Undo would do, when the app offers it.
    private func perform(_ act: Act) throws -> Undo? {
        switch act {
        case .addAccount:
            let group = pick([AccountGroup.bank, .cash, .loan, .creditCard, .creditCard])!
            let account = Account(id: random.id(), name: "Account \(chance(1...40))", group: group, owner: chance(1...6) == 1 ? .family : .mine,
                                  creditLimit: group == .creditCard ? money(10_000...100_000) : .zero)
            try store.save(account, figure: coin() ? money(0...90_000) : nil)
        case .changeAccount:
            guard var account = pick(store.ledger.accounts) else { return nil }
            if coin() { account.name = "Account \(chance(1...40))" }
            if account.group == .loan, chance(1...4) == 1 { account.group = .bank }
            if account.group == .creditCard, coin() { account.creditLimit = money(10_000...100_000) }
            var limit = chance(1...4) == 1 ? LimitChoice.own : .unchanged
            if account.group == .creditCard, chance(1...4) == 1 {
                let group = (coin() ? pick(store.ledger.groups) : nil) ?? LimitGroup(id: random.id(), name: "Shared", limit: money(50_000...200_000))
                limit = .shared(group, with: coin() ? Set(some(cards.map(\.id))) : nil)
            }
            try store.save(account, figure: coin() ? money(0...90_000) : nil, limit: limit)
        case .hideAccount: if let account = pick(store.ledger.accounts) { try store.setHidden(!account.isHidden, accountID: account.id) }
        case .takeOffHome: try store.setOffHome(coin(), accountIDs: some(store.ledger.accounts.map(\.id)))
        case .orderAccounts: try store.reorder(some(store.ledger.accounts.map(\.id).shuffled(using: &random)))
        case .deleteAccount:
            guard let account = pick(store.ledger.accounts) else { return nil }
            let place = pick(store.ledger.placesToMove(from: account.id))?.id
            return try store.delete(accountID: account.id, pick([nil, .withEntries, place.map { .movingEntries(to: $0) }])!)
        case .shareLimit:
            let group = coin() ? pick(store.ledger.groups) : nil
            try store.save(LimitGroup(id: group?.id ?? random.id(), name: "Shared", limit: coin() ? group?.limit ?? money(50_000...200_000) : money(50_000...200_000)),
                           cardIDs: Set(some(cards.map(\.id))), available: coin() ? money(0...50_000) : nil)
        case .confirm:
            guard let account = pick(store.ledger.accounts) else { return nil }
            let target = store.ledger.target(for: account.id), amount = account.group == .loan ? -money(0...90_000) : money(0...90_000)
            let pending = some(store.ledger.reviewItems(for: target, on: store.today).sorted { ($0.entry.id, "\($0.side)") < ($1.entry.id, "\($1.side)") }.map(\.id))
            try store.confirm(target, amount: amount, pending: Set(pending), hasInterest: pick([nil, true, false])!)
            if pending.isEmpty, account.group != .creditCard || account.creditLimit > .zero || account.limitGroupID != nil, store.ledger.figure(for: target, on: store.today) != amount {
                fail("a figure isn't what was just confirmed", log.count)
            }
        case .setBillDays:
            guard let card = pick(cards) else { return nil }
            if chance(1...4) == 1 { try store.removeBillDays(cardID: card.id) } else { try store.setBillDays(statement: chance(1...31), due: chance(1...31), cardID: card.id) }
        case .answerBill:
            guard let bill = pick(cards.compactMap { store.ledger.bills(of: $0.id, on: store.today)?.latest }) else { return nil }
            let back = store.undo(of: bill)
            var answer = bill.currentAnswer
            (answer.amount, answer.isPaid) = (coin() ? money(0...9_000) : nil, coin())
            try store.save(answer)
            return back
        case .payBill:
            guard let bill = pick(cards.compactMap { store.ledger.bills(of: $0.id, on: store.today)?.latest }) else { return nil }
            var payment = draft(.transfer)
            payment.toAccountID = bill.cardID
            let entry = try store.entry(from: payment), closing = coin() ? bill : nil, back = store.undo(ofPaying: entry, closing: closing)
            try store.save(entry, closing: closing)
            return back
        case .addCategory:
            let parent = coin() ? pick(store.categories.all) : nil
            try store.save(MoneyCategory(id: random.id(), name: "Category \(chance(1...30))", kind: coin() ? .expense : .income, parentID: parent?.id, breaksStreak: coin()))
        case .changeCategory:
            guard var category = pick(store.categories.all) else { return nil }
            (category.name, category.breaksStreak) = ("Category \(chance(1...30))", coin())
            category.parentID = coin() ? pick(store.categories.all)?.id : nil
            try store.save(category)
        case .orderCategories: try store.reorder(categoryIDs: store.categories.main(.expense).map(\.id).shuffled(using: &random))
        case .deleteCategory: if let category = pick(store.categories.all) { try store.delete(categoryID: category.id) }
        case .setBudgets: try store.setBudgets([coin() ? pick(store.categories.all)?.id : nil: coin() ? money(0...20_000) : nil])
        case .answerNoSpend: try store.setNoSpend(Set((0..<chance(1...8)).map { store.today.adding(days: -$0 + chance(0...1)) }), chance(1...4) > 1)
        case .seeRewards: try store.markRewardsSeen()
        case .addEntry: return try save(draft())
        case .changeEntry:
            guard let entry = pick(store.ledger.activity.sorted { $0.id < $1.id }) else { return nil }
            var changed = store.ledger.draft(editing: entry)
            let emi = changed.emi
            fill(&changed)
            changed.emi = coin() ? emi : nil
            return try save(changed)
        case .deleteEntry:
            guard let entry = pick(store.ledger.activity.sorted { $0.id < $1.id }) else { return nil }
            let back = store.undo(of: entry.id)
            try store.delete(entryID: entry.id)
            return back
        case .buyOnEMI:
            var purchase = draft(.expense)
            (purchase.accountID, purchase.emi) = (pick(cards)?.id, EMITerms(count: chance(1...12), firstDay: coin() ? purchase.day : nil))
            return try save(purchase)
        case .addRepeating:
            let draft = draft(), back = store.undo(of: draft.id)
            try store.save(store.entry(from: draft), repeating: terms())
            return back
        case .changeRepeat:
            guard let rule = pick(store.ledger.repeats.sorted { $0.id < $1.id }) else { return nil }
            var changed = store.ledger.draft(editing: rule)
            fill(&changed)
            changed.repeats = terms()
            let back = store.undo(ofRepeat: rule.id)
            try store.save(store.repeatRule(from: changed))
            return back
        case .stopRepeat:
            guard let rule = pick(store.ledger.repeats.sorted { $0.id < $1.id }) else { return nil }
            let back = store.undo(ofRepeat: rule.id)
            try store.stopRepeat(rule.id)
            return back
        case .subscribe:
            var draft = store.ledger.newSubscription(on: store.today.adding(days: -chance(0...90)), id: random.id())
            fill(&draft)
            return try subscribe(draft)
        case .changeSubscription:
            // Also makes a repeating entry one.
            guard let rule = pick(store.ledger.repeats.sorted { $0.id < $1.id }) else { return nil }
            var draft = store.ledger.draft(subscription: rule)
            if coin() { fill(&draft) }
            return try subscribe(draft)
        case .cancelSubscription:
            guard let rule = pick(store.ledger.repeats.sorted { $0.id < $1.id }) else { return nil }
            let back = store.undo(ofRepeat: rule.id)
            try store.cancelSubscription(rule.id)
            return back
        case .savePast:
            var past = (coin() ? pick(store.pastSubscriptions) : nil) ?? PastSubscription(id: random.id(), name: "", since: store.today, price: .zero)
            fill(&past)
            let back = store.undo(ofPast: past.id)
            try store.save(past)
            return back
        case .deletePast:
            guard let past = pick(store.pastSubscriptions) else { return nil }
            let back = store.undo(ofPast: past.id)
            try store.deletePastSubscription(past.id)
            return back
        case .saveLoan:
            let loans = store.ledger.accounts.filter { $0.group == .loan }
            var draft = coin() ? pick(loans).map { store.ledger.loanDraft($0.id, categories: store.categories, today: store.today) } ?? LoanDraft(id: random.id()) : LoanDraft(id: random.id())
            fill(&draft)
            try store.save(draft)
        case .changeLoan:
            guard var loan = pick(store.ledger.loans) else { return nil }
            loan.setRate(LoanRate(from: store.today.adding(days: chance(-60...60)), hundredths: chance(0...2_000)))
            if coin() { loan.emi = money(0...9_000) }
            if coin() { loan.history = history(of: loan) }
            let back = store.undo(ofLoan: loan.id)
            try store.save(loan)
            return back
        case .removeLoan:
            guard let loan = pick(store.ledger.loans) else { return nil }
            let back = store.undo(ofLoan: loan.id)
            try store.removeLoanDetails(loan.id)
            return back
        case .payLoan:
            guard let loan = pick(store.ledger.accounts.filter { $0.group == .loan }) else { return nil }
            var payment = store.ledger.loanPayment(to: loan.id, categories: store.categories, on: store.today.adding(days: chance(0...9)), id: random.id())
            fill(&payment)
            return try store.save(payment)
        case .changeLoanPayment:
            guard let rule = pick(store.ledger.repeats.filter { $0.entry.kind == .expense && $0.entry.toAccountID != nil }) else { return nil }
            var payment = LoanPaymentDraft(rule)
            if coin() { fill(&payment) }
            return try store.save(payment)
        case .star:
            guard let entry = pick(store.ledger.entries.sorted { $0.id < $1.id }) else { return nil }
            try store.save(Star(id: random.id(), addedAt: clock.now, entry: EntryTemplate(entry)))
        case .unstar:
            guard let star = pick(store.stars) else { return nil }
            try store.unstar(star.id)
            return Undo(.starSaved(star))
        case .letTimePass:
            clock.now += Double(chance(1...40)) * 6 * 3_600
            let ahead = store.state.glances(from: store.today, days: 11)
            store.refreshToday()
            // Nobody opened the app meanwhile, so the widgets showed what was worked out before.
            if trouble.struck == nil, let promised = ahead.first(where: { $0.day == store.today }), promised != Glance(ledger: store.ledger, budgets: store.budgets, today: store.today) {
                fail("the widgets promised something else for today", log.count, "\(promised) instead of \(Glance(ledger: store.ledger, budgets: store.budgets, today: store.today))")
            }
        case .openAgain: try openAgain()
        case .keepBackup: kept = store.backup()
        case .restoreBackup: if let kept { try store.restore(kept) }
        case .undo:
            guard !ways.isEmpty else { return nil }
            let way = ways.remove(at: coin() ? ways.count - 1 : chance(0...ways.count - 1))
            try store.send(way.back)
            if way.step == log.count - 1, contents != way.before { fail("Undo didn't bring back exactly what was there", log.count, contents.differences(from: way.before)) }
        case .bringIn:
            guard let file = try? ImportStoreTests.file(some(Self.rows)) else { return nil }
            let match = ImportMatch(file: file, ledger: store.ledger, categories: store.categories)
            try store.apply(match.changes(to: store.ledger, categories: store.categories, today: store.today, newID: ids))
        case .removeImport:
            try store.removeImported()
            if store.importedCount > 0 { fail("something imported is left", log.count) }
        }
        return nil
    }

    /// Money Manager's own entries. Every import has some of them.
    private static let rows: [ImportStoreTests.Row] = (0..<24).map { number in
        let date = 46_325.5 + Double(number * 2), account = ["Main Bank", "Blue Card CC", "Cash"][number % 3]
        return (date, account, ["🍜 Food", "🏠 Home", "💰 Salary"][number % 5 % 3], "Old \(number % 7)", "\(100 + number)", number % 5 % 3 == 2 ? "Income" : "Exp.")
    } + (1...4).map { (46_330.5 + [0, 30, 61, 92][$0 - 1], "Blue Card CC", "🏠 Home", "Fridge (\($0)/4)", "1000", "Exp.") }

    private func save(_ draft: EntryDraft) throws -> Undo {
        let back = store.undo(of: draft.id)
        if draft.emi == nil { try store.save(store.entry(from: draft)) } else { try store.save(store.plan(from: draft)) }
        return back
    }

    /// Some lines from before today. Now and then not in order, which has to be refused.
    private func history(of loan: Loan) -> [LoanLine] {
        let lines = (0..<chance(0...6)).map { _ in
            LoanLine(day: store.today.adding(days: -chance(0...400)), kind: pick(LoanLine.Kind.allCases)!, amount: money(0...20_000), isWorkedOut: coin())
        }
        return chance(1...4) == 1 ? lines : lines.sorted { $0.day < $1.day }
    }

    private func fill(_ draft: inout LoanDraft) {
        (draft.name, draft.owed, draft.disbursed) = (pick(["Flat", "Car", draft.name])!, coin() ? draft.owed : money(0...60_000), money(0...90_000))
        (draft.rate, draft.emi, draft.emiDay) = (chance(0...1_500), money(0...9_000), chance(0...31))
        (draft.sanctioned, draft.bankMonths, draft.hasInterest) = (coin() ? money(50_000...200_000) : nil, coin() ? chance(0...90) : nil, pick([nil, true, false])!)
        (draft.firstEMI, draft.payFrom) = (coin() ? store.today.adding(days: chance(-400...60)) : nil, coin() ? pick(store.ledger.accounts)?.id : nil)
        draft.categoryID = coin() ? pick(store.categories.all.filter { $0.kind == .expense })?.id : nil
    }

    private func terms() -> RepeatTerms { RepeatTerms(pick(Frequency.allCases)!, last: coin() ? store.today.adding(days: chance(-2...90)) : nil) }

    private func fill(_ payment: inout LoanPaymentDraft) {
        payment.amount = money(0...9_000)
        if !payment.isEMI { payment.frequency = coin() ? pick(Frequency.allCases) : payment.isNew ? nil : .weekly }
        (payment.first, payment.accountID) = (store.today.adding(days: chance(0...9)), coin() ? payment.accountID : pick(store.ledger.accounts)?.id)
        payment.last = coin() ? payment.first.adding(days: chance(-2...90)) : nil
        (payment.isInLoanFigure, payment.isInAccountFigure, payment.note) = (coin(), coin(), pick(["", "Extra"])!)
    }

    private func fill(_ draft: inout SubscriptionDraft) {
        (draft.name, draft.price, draft.frequency) = (pick(["", "Music", "Video", "Cloud"])!, coin() ? money(0...900) : draft.price, pick(Frequency.allCases)!)
        (draft.accountID, draft.categoryID) = (pick(store.ledger.accounts)?.id, coin() ? pick(store.categories.main(.expense))?.id : nil)
        (draft.hasDiscount, draft.fullPrice) = (coin(), coin() ? money(1...2_000) : nil)
        if coin() { draft.next = store.today.adding(days: chance(-2...20)) }
        if coin() { draft.fullPriceFrom = store.today.adding(days: chance(-10...60)) }
        if coin() { (draft.email, draft.notes) = ("me@example.com", "Offer") }
        if chance(1...4) == 1 { (draft.price, draft.hasDiscount) = (.zero, true) }
    }

    private func fill(_ past: inout PastSubscription) {
        (past.name, past.since, past.price) = (pick(["", "Films", "News"])!, store.today.adding(days: -chance(100...900)), money(0...900))
        past.cancelled = coin() ? past.since.adding(days: chance(-3...90)) : nil
        past.paidUntil = coin() ? past.since.adding(days: chance(0...400)) : nil
        (past.renewalPrice, past.frequency) = (coin() ? money(1...900) : nil, coin() ? pick(Frequency.allCases) : nil)
        (past.accountID, past.categoryID) = (coin() ? pick(store.ledger.accounts)?.id : nil, coin() ? pick(store.categories.all)?.id : nil)
    }

    private func subscribe(_ draft: SubscriptionDraft) throws -> Undo {
        let rule = try store.subscription(from: draft), back = store.undo(ofSaving: rule)
        try store.save(rule)
        return back
    }

    /// The app was closed or killed. Undo is gone with it.
    private func openAgain() throws {
        ways = []
        store = try Self.open(container, trouble, clock, ids)
    }

    // MARK: Rules

    /// The screen never shows something that isn't stored.
    private func checkStored(_ step: Int) {
        do {
            let stored = try Database(container).load()
            if store.state != stored { fail("what is shown isn't what is stored", step, contents.differences(from: Backup(madeAt: .distantPast, state: stored))) }
        } catch { fail("what is stored can't be read: \(error)", step) }
    }

    private func check(_ step: Int) {
        let ledger = store.ledger, accounts = Set(ledger.accounts.map(\.id)), categories = Set(store.categories.all.map(\.id))
        let used = ledger.activity.map(EntryTemplate.init) + ledger.repeats.map(\.entry)
        if (used + store.stars.map(\.entry)).contains(where: { !accounts.contains($0.accountID) || !($0.toAccountID.map(accounts.contains) ?? true) }) { fail("something uses an account that is gone", step) }
        if used.contains(where: { !($0.categoryID.map(categories.contains) ?? true) }) { fail("something uses a category that is gone", step) }
        if store.pastSubscriptions.contains(where: { !($0.accountID.map(accounts.contains) ?? true) || !($0.categoryID.map(categories.contains) ?? true) }) { fail("a past subscription uses something that is gone", step) }
        if !Set(store.pastSubscriptions.map(\.id)).isDisjoint(with: ledger.repeats.map(\.id)) { fail("a subscription is running and past", step) }
        if ledger.loans.contains(where: { loan in !ledger.accounts.contains { $0.id == loan.id && $0.group == .loan } }) { fail("loan details have no loan", step) }
        if ledger.loans.contains(where: { loan in ledger.emiRule(of: loan.id).map { $0.entry.amount != loan.emi } ?? false }) { fail("an EMI isn't the amount that is paid", step) }
        if (ledger.activity.map(EntryTemplate.init) + ledger.repeats.map(\.entry)).contains(where: { $0.kind == .expense && $0.toAccountID != nil && ledger.account($0.toAccountID)?.group != .loan }) {
            fail("something that isn't a loan is paid off", step)
        }
        // Looking ahead always gives an answer, and the years add up to it.
        for loan in ledger.loans where step % 5 == 0 {
            guard let outlook = ledger.future(of: loan.id, on: store.today)?.outlook else { continue }
            if outlook.years.map(\.principal).sum() != ledger.owed(on: loan.id, store.today) { fail("the years of a loan don't add up", step) }
        }
        if ledger.repeats.contains(where: { $0.next <= store.today }) { fail("a repeat stays in the past", step) }
        if ledger.repeats.contains(where: { $0.hasEnded || ($0.last != nil && ($0.subscription != nil || $0.entry.toAccountID.map(Loan.emiRuleID(of:)) == $0.id)) }) { fail("a repeat goes on after its last day", step) }
        if ledger.entries.contains(where: { $0.repeatID != nil && $0.amount == .zero }) { fail("something free was added", step) }
        if ledger.billAnswers.contains(where: { !accounts.contains($0.cardID) }) { fail("a bill has no card", step) }
        if ledger.accounts.contains(where: { account in account.limitGroupID.map { id in !ledger.groups.contains { $0.id == id } } ?? false }) { fail("a shared limit is gone", step) }
        if ledger.groups.contains(where: { group in !ledger.accounts.contains { $0.limitGroupID == group.id } }) { fail("nobody uses a shared limit", step) }
        for ids in [ledger.activity.map(\.id), ledger.accounts.map(\.id), ledger.checkpoints.map(\.id), store.categories.all.map(\.id), store.stars.map(\.id), store.pastSubscriptions.map(\.id)] where Set(ids).count != ids.count { fail("two things have one ID", step) }
        if ledger.entries.contains(where: { $0.emi.map { ledger.plan($0.planID) == nil } ?? false }) { fail("an instalment has no EMI", step) }
        do {
            if step % 10 == 0 { checkStored(step) }
            if step % 25 == 0 {
                let backup = store.backup(), other = try MoneyStore(container: MoneyStore.container(at: nil), now: { [clock] in clock.now })
                try other.restore(Backup(data: backup.data()))
                if other.backup() != backup { fail("a restored backup isn't the same", step, other.backup().differences(from: backup)) }
            }
        } catch { fail("a backup can't be made or restored: \(error)", step) }
    }
}
