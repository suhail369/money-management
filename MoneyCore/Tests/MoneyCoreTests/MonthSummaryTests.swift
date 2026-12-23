import Foundation
import Testing
@testable import MoneyCore

@Suite struct MonthSummaryTests {
    static let food = MoneyCategory(name: "Food", breaksStreak: false), groceries = MoneyCategory(name: "Groceries", parentID: food.id, breaksStreak: false)
    static let snacks = MoneyCategory(name: "Snacks", parentID: food.id), home = MoneyCategory(name: "Home", breaksStreak: false)
    static let games = MoneyCategory(name: "Games"), bills = MoneyCategory(name: "Bills", breaksStreak: false)
    static let subscriptions = MoneyCategory(name: "Subscriptions", parentID: bills.id, breaksStreak: false)
    static let tree = CategoryTree([food, groceries, snacks, home, games, bills, subscriptions])

    /// `month` counts from January 2026, so 12 is December.
    func spend(_ rupees: Int64, _ category: MoneyCategory? = nil, _ note: String = "", month: Int = 12, day: Int = 5, kind: EntryKind = .expense,
               from account: UUID = Sample.bank) -> LedgerEntry {
        LedgerEntry(kind: kind, day: Day(2026, month, day), createdAt: Sample.at(21), amount: Money(rupees: rupees), accountID: account, categoryID: category?.id, note: note)
    }

    /// The same amount in each of these months.
    func each(_ months: ClosedRange<Int>, _ rupees: Int64, _ category: MoneyCategory, _ note: String = "") -> [LedgerEntry] {
        months.map { spend(rupees, category, note, month: $0) }
    }

    func summary(_ entries: [LedgerEntry], month: Int = 12, today: Day = Sample.today, plans: [EMIPlan] = []) -> MonthSummary {
        MonthSummary(ledger: Sample.ledger(entries, plans: plans), categories: Self.tree, month: Month(2026, month), today: today)
    }

    func rupees(_ amount: Int64) -> Money { Money(rupees: amount) }

    // MARK: What changed

    @Test func aMonthThatIsOverIsComparedWithTheWholeMonthBefore() throws {
        let found = summary([spend(1_000, Self.home, month: 10, day: 31), spend(700, Self.home, month: 11, day: 30)], month: 11), comparison = try #require(found.comparison)
        #expect(found.spent == rupees(700))
        #expect(comparison.isWholeMonth)
        #expect(comparison.days == Day(2026, 11, 1)...Day(2026, 11, 30))
        #expect(comparison.earlierDays == Day(2026, 10, 1)...Day(2026, 10, 31))
        #expect(comparison.difference == rupees(-300))
        #expect(comparison.percent == "30%")
    }

    @Test func aRunningMonthIsComparedWithTheSameDays() throws {
        let entries = [spend(1_000, Self.home, month: 11, day: 23), spend(5_000, Self.home, month: 11, day: 24), spend(1_500, Self.home, day: 23)]
        let comparison = try #require(summary(entries).comparison)
        #expect(!comparison.isWholeMonth)
        #expect(comparison.earlierDays == Day(2026, 11, 1)...Day(2026, 11, 23))
        #expect(comparison.difference == rupees(500))
        #expect(comparison.changes.map(\.before) == [rupees(1_000)])
    }

    @Test func monthsOfDifferentLengthCompareWell() throws {
        let entries = [spend(100, Self.home, month: 2, day: 28), spend(300, Self.home, month: 3, day: 1), spend(300, Self.home, month: 1, day: 31)]
        #expect(try #require(summary(entries, month: 3, today: Day(2026, 3, 30)).comparison).earlierDays == Day(2026, 2, 1)...Day(2026, 2, 28))
        // On its last day a month is as good as over.
        #expect(try #require(summary(entries, month: 2, today: Day(2026, 2, 28)).comparison).difference == rupees(-200))
    }

    @Test func theFirstMonthHasNothingToCompareWith() {
        let found = summary([spend(500, Self.home)])
        #expect(found.spent == rupees(500))
        #expect(found.comparison == nil)
        #expect(!found.knowsUsual)
        // Nothing has happened yet in a month to come.
        #expect(summary([spend(500, Self.home, month: 11), spend(500, Self.home)], today: Day(2026, 11, 20)).comparison == nil)
    }

    @Test func aMonthAfterOneWithoutSpendingHasNoPercentage() throws {
        let comparison = try #require(summary([spend(500, Self.home, month: 10), spend(500, Self.home)]).comparison)
        #expect(comparison.difference == rupees(500))
        #expect(comparison.percent == nil)
    }

    @Test func theCategoriesThatMovedMostComeFirst() throws {
        let entries = [spend(900, Self.groceries, month: 11), spend(100, Self.snacks, month: 11), spend(2_000, Self.games, month: 11), spend(50, month: 11), spend(400, Self.bills, month: 11),
                       spend(950, Self.groceries), spend(900, Self.snacks), spend(7_000, Self.home), spend(400, Self.bills), spend(80, from: Sample.bank), spend(9_000, Self.home, from: Sample.family)]
        let changes = try #require(summary(entries).comparison).changes
        #expect(changes.map(\.topic) == [.category(Self.home.id), .category(Self.games.id), .category(Self.food.id), .noCategory])
        #expect(changes.map(\.difference) == [7_000, -2_000, 850, 30].map(rupees))
        #expect(changes.map(\.now) == [7_000, 0, 1_850, 80].map(rupees))
        // Snacks explain nearly all of Food. The others have no sub-categories.
        #expect(changes.map(\.mostly) == [nil, nil, Self.snacks.id, nil])
    }

    @Test func noSubCategoryIsNamedWhenSeveralMoved() throws {
        let entries = [spend(100, Self.home, month: 11), spend(500, Self.groceries), spend(500, Self.snacks), spend(100, Self.home)]
        #expect(try #require(summary(entries).comparison).changes.map(\.mostly) == [nil])
    }

    // MARK: Biggest spends

    @Test func theBiggestTenthAndItsPartOfTheTotal() throws {
        let small = (1...19).map { spend(100, Self.groceries, "Small \($0)", day: $0) }, big = [spend(5_000, Self.home, "Sofa"), spend(3_100, Self.home, "Lamp")]
        let biggest = try #require(summary(small + big + [spend(4_000, Self.home, kind: .refund), Sample.transfer(9_000, from: Sample.bank, to: Sample.savings, fee: 20)]).biggest)
        // 21 spends, so 3 of them. The transfer and the refund are none.
        #expect(biggest.count == 21)
        #expect(biggest.entries.map(\.note) == ["Sofa", "Lamp", "Small 19"])
        #expect(biggest.percent == "82%")
        #expect(summary((1...9).map { spend(100, Self.food, day: $0) }).biggest == nil)
    }

    // MARK: Ideas

    @Test func spendingAboveTheUsualIsAnIdea() {
        let entries = each(5...5, 1, Self.home) + each(6...10, 1_000, Self.games) + [spend(9_000, Self.games, month: 11)] + [spend(900, Self.games), spend(900, Self.games, day: 6)]
        let found = summary(entries)
        #expect(found.knowsUsual)
        // One expensive month doesn't change what is usual.
        #expect(found.ideas == [.init(reason: .aboveUsual(Self.games.id, spent: rupees(1_800), usual: rupees(1_000), oneOffs: []), saves: rupees(800))])
    }

    @Test func whatIsShownAddsUpInWholeRupees() throws {
        // The middle is 1,000.50, and no amount is a whole number of rupees.
        let past = each(5...8, 1_000, Self.games) + each(9...11, 1_001, Self.games)
        var spends = [spend(900, Self.games), spend(900, Self.games)]
        for index in spends.indices { spends[index].amount = Money(rupees: 900, paise: 20) }
        let idea = try #require(summary(past + spends).ideas.first)
        #expect(idea == .init(reason: .aboveUsual(Self.games.id, spent: rupees(1_800), usual: rupees(1_001), oneOffs: []), saves: rupees(799)))
    }

    @Test func aLittleMoreIsNoIdea() {
        let past = each(5...11, 4_000, Self.games)
        #expect(summary(past + [spend(2_300, Self.games), spend(2_400, Self.games)]).ideas.isEmpty)
        #expect(summary(each(5...11, 300, Self.games) + [spend(290, Self.games), spend(290, Self.games), spend(200, Self.games)]).ideas.isEmpty)
        #expect(!summary(past + [spend(2_500, Self.games), spend(2_500, Self.games)]).ideas.isEmpty)
    }

    @Test func aOneOffIsLeftOutAndNamed() throws {
        let past = each(5...11, 1_000, Self.games), console = spend(40_000, Self.games, "Console")
        #expect(summary(past + [console, spend(900, Self.games)]).ideas.isEmpty)
        let idea = try #require(summary(past + [console, spend(900, Self.games), spend(800, Self.games)]).ideas.first)
        #expect(idea == .init(reason: .aboveUsual(Self.games.id, spent: rupees(1_700), usual: rupees(1_000), oneOffs: [console]), saves: rupees(700)))
    }

    @Test func neededRareFamilyAndInstalmentSpendingGivesNoIdea() {
        let start = each(4...4, 1, Self.home)
        #expect(summary(start + each(5...11, 1_000, Self.groceries) + [spend(900, Self.groceries), spend(900, Self.groceries)]).ideas.isEmpty)
        // Only in two of six months.
        #expect(summary(start + each(5...6, 900, Self.home) + each(10...11, 1_000, Self.games) + [spend(900, Self.games), spend(900, Self.games)]).ideas.isEmpty)
        #expect(summary(start + each(5...11, 1_000, Self.games) + [spend(9_000, Self.games, from: Sample.family), spend(900, Self.games)]).ideas.isEmpty)
        var instalment = spend(950, Self.games)
        instalment.emi = EMILink(planID: UUID(), number: 2)
        #expect(summary(start + each(5...11, 1_000, Self.games) + [instalment, spend(900, Self.games)]).ideas.isEmpty)
    }

    @Test func aMonthWithLessBeforeIsAnIdeaForWhatIsBoughtOften() {
        let past = each(5...5, 1, Self.home) + [3_000, 2_800, 900, 3_100, 2_900, 3_000].enumerated().map { spend($1, Self.snacks, month: 6 + $0) }
        let often = (1...5).map { spend(500, Self.snacks, "Crisps", day: $0) }
        #expect(summary(past + often).ideas == [.init(reason: .lowerBefore(Self.snacks.id, spent: rupees(2_500), lowest: rupees(900), in: Month(2026, 8), oneOffs: []), saves: rupees(1_600))])
        #expect(summary(past + [spend(2_500, Self.snacks)]).ideas.isEmpty)
    }

    @Test func ideasNeedThreeFullMonths() {
        // It began in August, so only September to November are whole.
        let now = [spend(900, Self.games), spend(900, Self.games)]
        #expect(summary(each(8...11, 1_000, Self.games) + now).ideas.count == 1)
        let early = summary(each(9...11, 1_000, Self.games) + now)
        #expect(early.ideas.isEmpty)
        #expect(!early.knowsUsual)
    }

    @Test func aHabitIsTheSameSmallThingAgainAndAgain() throws {
        // Two spellings, in two of the three full months. This month isn't over, so it doesn't count.
        let habit = (1...4).map { spend(200, Self.snacks, "Cold coffee", month: 9, day: $0) } + (1...3).map { spend(200, Self.snacks, "cold Coffee", month: 11, day: $0) }
        let start = each(7...7, 1, Self.home), found = summary(start + habit + [spend(200, Self.snacks, "Cold coffee")])
        let idea = try #require(found.ideas.first)
        #expect(idea.saves == Money(paise: 23_333))
        #expect(idea.reason == .habit(name: "Cold coffee", topic: .note(NoteIndex.key("Cold coffee")), times: 7, amount: rupees(1_400), months: Month(2026, 9)...Month(2026, 11)))
        // In one month only, too few, too little, or needed.
        #expect(summary(start + (1...8).map { spend(200, Self.snacks, "Cold coffee", month: 10, day: $0) }).ideas.isEmpty)
        #expect(summary(start + habit.dropLast(2)).ideas.isEmpty)
        #expect(summary(start + habit.map { spend(80, Self.snacks, $0.note, month: $0.day.month, day: $0.day.day) }).ideas.isEmpty)
        #expect(summary(start + habit.map { spend(200, Self.groceries, $0.note, month: $0.day.month, day: $0.day.day) }).ideas.isEmpty)
    }

    @Test func aHabitIsNotNamedTwice() {
        let past = (6...11).flatMap { month in (1...3).map { spend(400, Self.snacks, "Cold coffee", month: month, day: $0) } }
        let ideas = summary(each(5...5, 1, Self.home) + past + (1...5).map { spend(400, Self.snacks, "Cold coffee", day: $0) }).ideas
        #expect(ideas.count == 1)
        guard case .aboveUsual = ideas.first?.reason else { Issue.record("not the category"); return }
    }

    @Test func paymentsThatComeEveryMonthAreAddedUp() {
        let start = each(6...6, 1, Self.home)
        let entries = start + each(9...11, 119, Self.games, "Music") + each(9...11, 649, Self.subscriptions, "Films") + each(9...11, 22_000, Self.home, "Rent") + each(9...10, 99, Self.games, "Cloud")
        #expect(summary(entries).ideas == [.init(reason: .regularPayments([.init(name: "Films", topic: .note(NoteIndex.key("Films")), amount: rupees(649)), .init(name: "Music", topic: .note(NoteIndex.key("Music")), amount: rupees(119))]), saves: rupees(768))])
        // Twice in a month, or at another price, isn't the same payment.
        #expect(summary(start + each(9...11, 119, Self.games, "Music") + [spend(119, Self.games, "Music", month: 10, day: 9)]).ideas.isEmpty)
        #expect(summary(start + each(9...10, 119, Self.games, "Music") + [spend(149, Self.games, "Music", month: 11)]).ideas.isEmpty)
    }

    @Test func theBiggestFiveIdeasComeFirst() {
        let many = (1...7).map { MoneyCategory(name: "Fun \($0)") }
        let entries = each(5...5, 1, Self.home) + many.enumerated().flatMap { index, category in
            each(6...11, 1_000, category) + [spend(900, category), spend(900, category), spend(Int64(100 * index), category)]
        }
        let found = MonthSummary(ledger: Sample.ledger(entries), categories: CategoryTree([Self.home] + many), month: Month(2026, 12), today: Sample.today)
        #expect(found.ideas.map(\.saves) == [1_400, 1_300, 1_200, 1_100, 1_000].map(rupees))
    }
}
