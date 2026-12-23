import Foundation
import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

@MainActor @Suite struct CategoryStoreTests {
    let today = Day(2026, 12, 23)
    let food = MoneyCategory(name: "Food", emoji: "🍔")
    let home = MoneyCategory(name: "Home", emoji: "🏠")

    func makeStore(url: URL? = nil) throws -> MoneyStore {
        try MoneyStore(container: MoneyStore.container(at: url), now: { [today] in today.date() })
    }

    func withFolder(_ work: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try work(folder.appending(path: "money.store"))
    }

    @Test func everythingIsThereAfterReopening() throws {
        try withFolder { url in
            let groceries = MoneyCategory(name: "Groceries", emoji: "👨‍👩‍👧", parentID: food.id, breaksStreak: false)
            let salary = MoneyCategory(name: "Salary", kind: .income)
            do {
                let store = try makeStore(url: url)
                for category in [food, home, groceries, salary] { try store.save(category) }
                try store.reorder(categoryIDs: [home.id, food.id])
            }
            let store = try makeStore(url: url)
            #expect(store.categories.main(.expense) == [home, food])
            #expect(store.categories.subcategories(of: food.id) == [groceries])
            #expect(store.categories.main(.income) == [salary])
        }
    }

    /// Storage made before categories existed must still open, with nothing lost.
    @Test func olderStorageStillOpens() throws {
        try withFolder { url in
            let bank = Account(name: "Main Bank", group: .bank)
            do {
                let schema = Schema([AccountRecord.self, LimitGroupRecord.self, CheckpointRecord.self, EntryRecord.self])
                let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
                let context = ModelContext(container)
                context.insert(AccountRecord(bank))
                context.insert(CheckpointRecord(Confirmation(checkpoint: Checkpoint(target: .account(bank.id), day: today, at: today.date(), amount: Money(rupees: 500)), correction: nil)))
                try context.save()
            }
            let store = try makeStore(url: url)
            #expect(store.ledger.balance(of: bank.id, on: today) == Money(rupees: 500))
            try store.save(food)
            #expect(store.categories.all == [food])
        }
    }

    @Test func namesAreCheckedAmongSiblings() throws {
        let store = try makeStore()
        try store.save(food)
        try store.save(home)
        #expect(throws: StoreError.nameMissing) { try store.save(MoneyCategory(name: "  ")) }
        #expect(throws: StoreError.nameMissing) { try store.save(MoneyCategory(name: "🍔")) }
        #expect(throws: StoreError.categoryNameTaken) { try store.save(MoneyCategory(name: " food ")) }
        // The same name is fine as income, or inside different categories.
        try store.save(MoneyCategory(name: "Food", kind: .income))
        try store.save(MoneyCategory(name: "Other", parentID: food.id))
        try store.save(MoneyCategory(name: "Other", parentID: home.id))
        #expect(throws: StoreError.categoryNameTaken) { try store.save(MoneyCategory(name: "OTHER", parentID: food.id)) }
        var renamed = food
        renamed.name = "FOOD"
        try store.save(renamed)
        #expect(store.categories[food.id]?.name == "FOOD")
    }

    @Test func emojiTypedInTheNameIsUsed() throws {
        let store = try makeStore()
        let pets = MoneyCategory(name: "🐶 Pets"), gym = MoneyCategory(name: "💪 Gym", emoji: "🏋️")
        try store.save(pets)
        try store.save(gym)
        #expect(store.categories[pets.id]?.emoji == "🐶")
        #expect(store.categories[pets.id]?.name == "Pets")
        // An emoji that was picked wins, and the name stays as typed.
        #expect(store.categories[gym.id]?.emoji == "🏋️")
        #expect(store.categories[gym.id]?.name == "💪 Gym")
    }

    @Test func onlyTwoLevels() throws {
        let store = try makeStore()
        let groceries = MoneyCategory(name: "Groceries", parentID: food.id)
        for category in [food, home, groceries] { try store.save(category) }
        #expect(throws: StoreError.parentNotAllowed) { try store.save(MoneyCategory(name: "Fruit", parentID: groceries.id)) }
        #expect(throws: StoreError.parentNotAllowed) { try store.save(MoneyCategory(name: "Lost", parentID: UUID())) }
        var nested = food
        nested.parentID = home.id
        #expect(throws: StoreError.parentNotAllowed) { try store.save(nested) }
        nested.parentID = food.id
        #expect(throws: StoreError.parentNotAllowed) { try store.save(nested) }
        #expect(store.categories[food.id] == food)
    }

    @Test func movesBetweenLevelsAndGoesLast() throws {
        let store = try makeStore()
        var fuel = MoneyCategory(name: "Fuel", parentID: food.id)
        let rent = MoneyCategory(name: "Rent", parentID: home.id)
        for category in [food, home, fuel, rent] { try store.save(category) }
        fuel.parentID = home.id
        try store.save(fuel)
        #expect(store.categories.subcategories(of: home.id).map(\.name) == ["Rent", "Fuel"])
        #expect(store.categories.subcategories(of: food.id).isEmpty)
        fuel.parentID = nil
        try store.save(fuel)
        #expect(store.categories.main(.expense).map(\.name) == ["Food", "Home", "Fuel"])
    }

    @Test func subcategoryTakesItsParentsKind() throws {
        let store = try makeStore()
        let salary = MoneyCategory(name: "Salary", kind: .income), bonus = MoneyCategory(name: "Bonus", kind: .expense, parentID: salary.id)
        try store.save(salary)
        try store.save(bonus)
        #expect(store.categories[bonus.id]?.kind == .income)
    }

    @Test func deletingTakesSubcategoriesButNeverHistory() throws {
        let store = try makeStore()
        let bank = Account(name: "Main Bank", group: .bank)
        let groceries = MoneyCategory(name: "Groceries", parentID: food.id), rent = MoneyCategory(name: "Rent", parentID: home.id)
        try store.save(bank, figure: Money(rupees: 1_000))
        for category in [food, home, groceries, rent] { try store.save(category) }
        let entry = LedgerEntry(kind: .expense, day: today, createdAt: today.date(), amount: Money(rupees: 5), accountID: bank.id, categoryID: groceries.id)
        try store.save(entry)

        #expect(!store.canDelete(categoryID: food.id) && !store.canDelete(categoryID: groceries.id))
        #expect(throws: StoreError.categoryInUse) { try store.delete(categoryID: food.id) }
        #expect(store.categories.all.count == 4)
        try store.delete(categoryID: home.id)
        #expect(Set(store.categories.all) == [food, groceries])
        try store.delete(entryID: entry.id)
        try store.delete(categoryID: food.id)
        #expect(store.categories.all.isEmpty)
    }

    @Test func starterSetOnlyFillsAnEmptyList() throws {
        let store = try makeStore()
        try store.addStarterCategories()
        #expect(store.categories.all.count == MoneyCategory.starters().count)
        #expect(store.categories.main(.expense).map(\.name) == CategoryTree(MoneyCategory.starters()).main(.expense).map(\.name))
        try store.addStarterCategories()
        #expect(store.categories.all.count == MoneyCategory.starters().count)
    }
}
