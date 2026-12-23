import Foundation
import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

@MainActor @Suite struct BudgetStoreTests {
    let clock = Clock(Day(2026, 12, 23))
    let december = Month(2026, 12), january = Month(2027, 1)
    let food = MoneyCategory(name: "Food")

    func makeStore(url: URL? = nil) throws -> MoneyStore {
        try MoneyStore(container: MoneyStore.container(at: url), now: { [clock] in clock.now })
    }

    func withFolder(_ work: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try work(folder.appending(path: "money.store"))
    }

    @Test func isThereAfterReopening() throws {
        try withFolder { url in
            do {
                let store = try makeStore(url: url)
                try store.save(food)
                try store.setBudgets([nil: Money(rupees: 80_000), food.id: Money(rupees: 9_000, paise: 50)])
            }
            let store = try makeStore(url: url)
            #expect(store.budgets.amount(in: december) == Money(rupees: 80_000))
            #expect(store.budgets.amount(food.id, in: december) == Money(rupees: 9_000, paise: 50))
        }
    }

    /// Storage made before budgets existed must still open, with nothing lost.
    @Test func olderStorageStillOpens() throws {
        try withFolder { url in
            do {
                let schema = Schema([AccountRecord.self, LimitGroupRecord.self, CheckpointRecord.self, EntryRecord.self, CategoryRecord.self])
                let context = ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)))
                context.insert(CategoryRecord(food, order: 0))
                try context.save()
            }
            let store = try makeStore(url: url)
            #expect(store.categories.all == [food])
            try store.setBudgets([nil: Money(rupees: 1_000)])
            #expect(store.budgets.amount(in: december) == Money(rupees: 1_000))
        }
    }

    @Test func changingItLeavesEarlierMonthsAlone() throws {
        let store = try makeStore()
        try store.setBudgets([nil: Money(rupees: 50_000)])
        try store.setBudgets([nil: Money(rupees: 55_000)])
        #expect(store.budgets.amount(in: december) == Money(rupees: 55_000))
        clock.now = Day(2027, 1, 2).date()
        store.refreshToday()
        try store.setBudgets([nil: Money(rupees: 60_000)])
        #expect(store.budgets.amount(in: december) == Money(rupees: 55_000))
        #expect(store.budgets.amount(in: january) == Money(rupees: 60_000))
        try store.setBudgets([nil: nil])
        #expect(store.budgets.amount(in: december) == Money(rupees: 55_000))
        #expect(store.budgets.amount(in: january) == nil)
    }

    @Test func aWrongOneSavesNothing() throws {
        let store = try makeStore()
        let salary = MoneyCategory(name: "Salary", kind: .income)
        try store.save(food)
        try store.save(salary)
        #expect(throws: StoreError.categoryNotAllowed) { try store.setBudgets([nil: Money(rupees: 10), salary.id: Money(rupees: 10)]) }
        #expect(throws: StoreError.categoryNotAllowed) { try store.setBudgets([nil: Money(rupees: 10), UUID(): Money(rupees: 10)]) }
        #expect(throws: StoreError.amountMissing) { try store.setBudgets([nil: Money(rupees: 10), food.id: .zero]) }
        #expect(throws: StoreError.amountMissing) { try store.setBudgets([nil: Money(rupees: -10)]) }
        #expect(store.budgets == BudgetPlan())
    }

    @Test func goesWithItsCategory() throws {
        try withFolder { url in
            let groceries = MoneyCategory(name: "Groceries", parentID: food.id)
            do {
                let store = try makeStore(url: url)
                try store.save(food)
                try store.save(groceries)
                try store.setBudgets([nil: Money(rupees: 9_000), food.id: Money(rupees: 5_000), groceries.id: Money(rupees: 2_000)])
                try store.delete(categoryID: food.id)
            }
            let store = try makeStore(url: url)
            #expect(store.budgets == BudgetPlan([Budget(from: december, amount: Money(rupees: 9_000))]))
        }
    }
}
