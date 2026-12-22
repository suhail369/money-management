import Foundation
import MoneyCore
import Observation
import SwiftUI

/// Invented data for the gallery. Every total on screen is worked out by MoneyCore.
@MainActor @Observable
final class SampleStore {
    struct Category: Identifiable, Hashable {
        let id = UUID()
        let name: String
        let symbol: String
        let color: Color
        var breaksStreak: Bool { StreakDefault.breaksStreak(category: name) }
    }

    let today = Day(2026, 12, 23)
    let budget = Money(rupees: 80_000)

    let food = Category(name: "Eating out", symbol: "fork.knife", color: .iconOrange)
    let transport = Category(name: "Transport", symbol: "car.fill", color: .iconBlue)
    let home = Category(name: "Home", symbol: "house.fill", color: .iconGreen)
    let shopping = Category(name: "Shopping", symbol: "bag.fill", color: .iconViolet)
    let salary = Category(name: "Salary", symbol: "banknote.fill", color: .iconGreen)
    var categories: [Category] { [food, transport, shopping, home, salary] }

    let mainBank = Account(name: "Main Bank", group: .bank)
    let savings = Account(name: "Savings", group: .savings)
    let cash = Account(name: "Cash", group: .cash)
    let travelCard = Account(name: "Travel Card", group: .creditCard, creditLimit: Money(rupees: 100_000))
    let dailyCard = Account(name: "Daily Card", group: .creditCard, creditLimit: Money(rupees: 50_000))
    let parents = Account(name: "Parents", group: .bank, owner: .family)
    var accounts: [Account] { [mainBank, savings, cash, travelCard, dailyCard, parents] }

    private(set) var entries: [LedgerEntry] = []
    private var checkpoints: [Checkpoint] = []
    private var plan: EMIPlan
    private var noSpendTaps: Set<Day> = []
    private var lastSaved: UUID?

    init() {
        let morning = Day(2026, 12, 1).date()
        plan = EMIPlan(cardID: travelCard.id, purchasePrice: Money(rupees: 25_002), instalmentAmount: Money(rupees: 4_167), count: 6,
                       firstDay: Day(2026, 8, 20), purchaseDay: Day(2026, 8, 1), createdAt: morning, categoryID: home.id, note: "Refrigerator")

        func add(_ kind: EntryKind, _ rupees: Int64, _ day: Int, _ account: Account, to: Account? = nil, _ category: Category? = nil, _ note: String) {
            entries.append(LedgerEntry(kind: kind, day: Day(2026, 12, day), createdAt: morning, amount: Money(rupees: rupees),
                                       accountID: account.id, toAccountID: to?.id, categoryID: category?.id, note: note))
        }
        add(.transfer, 12_000, 23, mainBank, to: travelCard, nil, "Card bill paid")
        add(.expense, 640, 15, mainBank, food, "Butter Chicken")
        add(.expense, 700, 15, travelCard, transport, "Taxi")
        add(.expense, 12_000, 12, dailyCard, shopping, "Winter jacket")
        add(.expense, 3_000, 9, mainBank, shopping, "Online order")
        add(.expense, 3_000, 6, mainBank, shopping, "Online order")
        add(.expense, 6_693, 3, mainBank, shopping, "Online order")
        add(.expense, 45_000, 1, mainBank, home, "Rent")
        add(.income, 110_000, 1, mainBank, salary, "Salary")
        entries += plan.missingEntries(posted: [], through: today)

        for (account, rupees) in [(mainBank, 80_000), (savings, 35_000), (cash, 5_000), (travelCard, 70_000), (dailyCard, 37_333), (parents, 21_000)] {
            checkpoints.append(Checkpoint(target: .account(account.id), day: today, at: today.date(), amount: Money(rupees: Int64(rupees))))
        }
        noSpendTaps = Set([2, 4, 5, 7, 8, 11, 13, 14, 16, 17, 18, 19, 20, 21, 22].map { Day(2026, 12, $0) })
    }

    var ledger: Ledger { Ledger(accounts: accounts, entries: entries, checkpoints: checkpoints, plans: [plan]) }

    var budgetReport: BudgetReport? {
        let ledger = ledger
        return BudgetReport(budget: budget, spent: ledger.spending(in: today.inMonth).total, emiStillDue: ledger.emiStillDue(after: today), today: today)
    }

    var streak: StreakReport {
        let days = ledger.streakDays(ignoring: Set(categories.filter { !$0.breaksStreak }.map(\.id)))
        return StreakReport(breakingDays: days.breaking, answeredDays: days.answered.union(noSpendTaps), startDay: Day(2026, 12, 1), today: today)
    }

    var notes: NoteIndex {
        let past = ["Chicken", "Chicken", "Chicken Burger", "Chips", "Chai", "Milk", "Medicine", "Movie tickets", "Petrol", "Pizza", "Haircut"]
        return NoteIndex(uses: past.map { NoteUse(text: $0, day: Day(2026, 11, 20)) } + entries.map { NoteUse(text: $0.note, day: $0.day) })
    }

    /// Newest day first.
    var recentDays: [(day: Day, entries: [LedgerEntry])] {
        Dictionary(grouping: entries.filter { $0.day.inMonth == today.inMonth }, by: \.day)
            .sorted { $0.key > $1.key }.prefix(3).map { ($0.key, $0.value) }
    }

    func account(_ id: UUID?) -> Account? { accounts.first { $0.id == id } }
    func category(_ id: UUID?) -> Category? { categories.first { $0.id == id } }

    func addExpense(_ amount: Money, category: Category, note: String) {
        // One minute after the balance was confirmed, and marked as not in it yet.
        let checkpoint = ledger.latestCheckpoint(for: .account(mainBank.id))
        let entry = LedgerEntry(kind: .expense, day: today, createdAt: today.date().addingTimeInterval(60), amount: amount, accountID: mainBank.id,
                                categoryID: category.id, note: note,
                                fromChoice: checkpoint.map { InclusionChoice(checkpointID: $0.id, isIncluded: false) })
        entries.append(entry)
        lastSaved = entry.id
    }

    func undoLastSave() {
        entries.removeAll { $0.id == lastSaved }
        lastSaved = nil
    }
}

extension Day {
    /// Such as `Wed 23`.
    var shortTitle: String { date().formatted(.dateTime.weekday(.abbreviated).day()) }
}
