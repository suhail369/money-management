import Foundation
import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

@MainActor @Suite struct StreakStoreTests {
    let clock = Clock(Day(2026, 12, 23))
    let today = Day(2026, 12, 23)

    func makeStore(url: URL? = nil) throws -> MoneyStore {
        try MoneyStore(container: MoneyStore.container(at: url), now: { [clock] in clock.now })
    }

    func withFolder(_ work: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try work(folder.appending(path: "money.store"))
    }

    func days(_ ago: some Sequence<Int>) -> Set<Day> { Set(ago.map { today.adding(days: -$0) }) }

    @Test func answersAreThereAfterReopening() throws {
        try withFolder { url in
            do { try makeStore(url: url).setNoSpend(days(0..<3), true) }
            let store = try makeStore(url: url)
            #expect(store.noSpendDays == days(0..<3))
            #expect(store.streak.current == 3)
        }
    }

    /// Storage made before streaks existed must still open, with nothing lost.
    @Test func olderStorageStillOpens() throws {
        try withFolder { url in
            do {
                let schema = Schema([AccountRecord.self, LimitGroupRecord.self, CheckpointRecord.self, EntryRecord.self, CategoryRecord.self, BudgetRecord.self])
                let context = ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)))
                context.insert(BudgetRecord(Budget(from: Month(2026, 12), amount: Money(rupees: 900))))
                try context.save()
            }
            let store = try makeStore(url: url)
            #expect(store.budgets.amount(in: Month(2026, 12)) == Money(rupees: 900))
            try store.setNoSpend([today], true)
            #expect(store.noSpendDays == [today])
        }
    }

    @Test func anAnswerCanBeTakenBack() throws {
        try withFolder { url in
            do {
                let store = try makeStore(url: url)
                try store.setNoSpend(days(0..<4), true)
                // Answering again doesn't store it twice, or it would survive being taken back.
                try store.setNoSpend(days(0..<2), true)
                try store.setNoSpend(days([0]), false)
            }
            #expect(try makeStore(url: url).noSpendDays == days(1..<4))
        }
    }

    @Test func theFutureCannotBeAnswered() throws {
        let store = try makeStore()
        try store.setNoSpend([today.adding(days: 1), today], true)
        #expect(store.noSpendDays == [today])
    }

    @Test func aRewardIsGivenOnceForEachStreak() throws {
        try withFolder { url in
            do {
                let store = try makeStore(url: url)
                #expect(store.newReward == nil)
                try store.setNoSpend(days(0..<7), true)
                #expect(store.newReward == 7)
                try store.markRewardsSeen()
                #expect(store.newReward == nil)
            }
            #expect(try makeStore(url: url).newReward == nil)

            // Spending ends it. The next full week earns the reward again.
            let bank = Account(name: "Main Bank", group: .bank)
            do {
                let store = try makeStore(url: url)
                try store.save(bank, figure: nil)
                clock.now = today.adding(days: 1).date()
                store.refreshToday()
                try store.save(LedgerEntry(kind: .expense, day: store.today, createdAt: clock.now, amount: Money(rupees: 9), accountID: bank.id))
                #expect(store.streak.current == 0)
                #expect(store.streak.earned == [3, 7])
                clock.now = today.adding(days: 8).date()
                store.refreshToday()
                try store.setNoSpend(Set((2...8).map { today.adding(days: $0) }), true)
                #expect(store.newReward == 7)
                try store.markRewardsSeen()
            }
            #expect(try makeStore(url: url).newReward == nil)
        }
    }

    @Test func followsTheSwitchOnACategory() throws {
        let store = try makeStore()
        let bank = Account(name: "Main Bank", group: .bank)
        var food = MoneyCategory(name: "Food", breaksStreak: true)
        try store.save(bank, figure: nil)
        try store.save(food)
        try store.setNoSpend(days(0..<3), true)
        try store.save(LedgerEntry(kind: .expense, day: today, createdAt: clock.now, amount: Money(rupees: 9), accountID: bank.id, categoryID: food.id))
        #expect(store.streak.current == 0)
        food.breaksStreak = false
        try store.save(food)
        #expect(store.streak.current == 3)
    }
}
