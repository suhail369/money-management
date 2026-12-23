import Foundation
import Testing
@testable import MoneyCore

@Suite struct StatsTests {
    static let food = MoneyCategory(name: "Food"), groceries = MoneyCategory(name: "Groceries", parentID: food.id)
    static let snacks = MoneyCategory(name: "Snacks", parentID: food.id)
    static let home = MoneyCategory(name: "Home"), shoes = MoneyCategory(name: "Shoes"), salary = MoneyCategory(name: "Salary", kind: .income)
    static let tree = CategoryTree([food, groceries, snacks, home, shoes, salary])
    let december = Period.month(Month(2026, 12))

    func entry(_ rupees: Int64, _ category: MoneyCategory? = nil, note: String = "", day: Day = Sample.today, from account: UUID = Sample.bank,
               hour: Int = 21) -> LedgerEntry {
        entry(.expense, rupees, category, note: note, day: day, from: account, hour: hour)
    }

    func entry(_ kind: EntryKind, _ rupees: Int64, _ category: MoneyCategory? = nil, note: String = "", day: Day = Sample.today,
               from account: UUID = Sample.bank, hour: Int = 21) -> LedgerEntry {
        LedgerEntry(kind: kind, day: day, createdAt: Sample.at(hour), amount: Money(rupees: rupees), accountID: account, categoryID: category?.id, note: note)
    }

    func stats(_ entries: [LedgerEntry], plans: [EMIPlan] = [], _ kind: CategoryKind = .expense) -> Stats {
        Stats(ledger: Sample.ledger(entries, plans: plans), categories: Self.tree, kind: kind)
    }

    /// A bit of everything, so totals can be compared between screens.
    var mixed: [LedgerEntry] {
        [entry(1_000, Self.groceries, note: "Rice"), entry(300, Self.food), entry(4_000, Self.home, day: Day(2026, 12, 1)), entry(700, day: Day(2026, 12, 7)),
         entry(.refund, 200, Self.groceries, day: Day(2026, 12, 6)), entry(.income, 60_000, Self.salary, day: Day(2026, 12, 1)),
         entry(950, Self.food, from: Sample.family), entry(2_000, Self.shoes, day: Day(2026, 11, 30), from: Sample.soloCard),
         Sample.transfer(20_000, from: Sample.bank, to: Sample.soloCard, fee: 15), entry(500, Self.food, day: Day(2025, 12, 23))]
    }

    @Test func listsMainCategoriesBiggestFirstAndAddsUpToTheTotal() {
        let stats = stats(mixed), lines = stats.lines(in: december)
        #expect(lines.map(\.topic) == [.category(Self.home.id), .category(Self.food.id), .noCategory, .fees])
        #expect(lines.map(\.amount) == [4_000, 1_100, 700, 15].map { Money(rupees: $0) })
        #expect(lines.map(\.amount).sum() == stats.total(in: december))
        #expect(abs(lines.compactMap(\.share).reduce(0, +) - 1) < 0.000_001)
    }

    @Test func sharesAreWholePercentagesAndNeverHideASmallOne() {
        let shares = { (entries: [LedgerEntry]) in stats(entries).lines(in: december).map(\.percent) }
        #expect(shares([entry(9_960, Self.home), entry(30, Self.food), entry(10, Self.shoes)]) == [">99%", "<1%", "<1%"])
        #expect(shares([entry(985, Self.home), entry(15, Self.food)]) == ["99%", "2%"])
        #expect(shares([entry(500, Self.home)]) == ["100%"])
        #expect(shares([entry(500, Self.home), entry(.refund, 80, Self.food)]) == ["100%", nil])
    }

    @Test func everyScreenShowsTheSameTotals() throws {
        let ledger = Sample.ledger(mixed), stats = stats(mixed)
        let month = try #require(ledger.months(in: 2026, today: Sample.today).first), days = ledger.days(in: Month(2026, 12))
        #expect(stats.total(in: december) == ledger.spending(in: Month(2026, 12)).total)
        #expect(month.spent == stats.total(in: december))
        #expect(days.map(\.spent).sum() == stats.total(in: december))
        #expect(month.weeks.map(\.spent).sum() == month.spent)
        #expect(month.received == Money(rupees: 60_000))
        #expect(month.weeks.map(\.received).sum() == month.received)
        #expect(days.map(\.received).sum() == month.received)
        #expect(self.stats(mixed, .income).total(in: december) == month.received)
        let paid = stats.paidFrom(in: december)
        #expect(paid.accounts + paid.cards == stats.total(in: december))
        #expect(stats.notes(in: december).map(\.amount).sum() == stats.total(in: december))
    }

    @Test func aCategoryWithMoreRefundedThanSpentComesLastAndHasNoShare() {
        let lines = stats([entry(100, Self.food), entry(300, Self.home), entry(.refund, 900, Self.shoes)]).lines(in: december)
        #expect(lines.map(\.topic) == [.category(Self.home.id), .category(Self.food.id), .category(Self.shoes.id)])
        #expect(lines.map(\.share) == [0.75, 0.25, nil])
        #expect(lines.last?.amount == Money(rupees: -900))
    }

    @Test func fullyReturnedThingsLeaveTheList() {
        #expect(stats([entry(900, Self.shoes), entry(.refund, 900, Self.shoes)]).lines(in: december).isEmpty)
    }

    @Test func anEMICountsOneInstalmentAtATime() {
        let plan = EMIPlan(cardID: Sample.soloCard, purchasePrice: Money(rupees: 6_000), instalmentAmount: Money(rupees: 1_000), count: 6,
                           firstDay: Day(2026, 11, 20), purchaseDay: Day(2026, 11, 2), createdAt: Sample.at(9), categoryID: Self.home.id, note: "Fridge")
        let stats = stats(plan.missingEntries(posted: [], through: Sample.today), plans: [plan])
        #expect(stats.total(in: december) == Money(rupees: 1_000))
        #expect(stats.total(in: .year(2026), of: .category(Self.home.id)) == Money(rupees: 2_000))
        #expect(stats.paidFrom(in: december).cards == Money(rupees: 1_000))
        #expect(stats.notes(in: .year(2026)).map(\.name) == ["Fridge"])
    }

    @Test func paidFromKeepsCardsApart() {
        let paid = stats([entry(500), entry(300, from: Sample.soloCard), entry(.refund, 100, from: Sample.soloCard), entry(50, from: Sample.savings)]).paidFrom(in: december)
        #expect(paid.accounts == Money(rupees: 550))
        #expect(paid.cards == Money(rupees: 200))
    }

    @Test func subcategoriesAddUpToTheirMainCategory() {
        let stats = stats([entry(600, Self.groceries), entry(300, Self.food), entry(100, Self.snacks), entry(5_000, Self.home)])
        let inside = stats.subcategories(of: Self.food.id, in: december)
        #expect(inside.map(\.topic) == [.category(Self.groceries.id), .category(Self.food.id), .category(Self.snacks.id)])
        #expect(inside.map(\.share) == [0.6, 0.3, 0.1])
        #expect(stats.total(in: december, of: .category(Self.food.id)) == Money(rupees: 1_000))
        #expect(stats.total(in: december, of: .category(Self.snacks.id)) == Money(rupees: 100))
        #expect(stats.subcategories(of: Self.home.id, in: december).isEmpty)
    }

    @Test func aDeletedCategoryCountsAsNone() {
        let gone = MoneyCategory(name: "Gone")
        #expect(stats([entry(100, gone), entry(50)]).lines(in: december).map(\.amount) == [Money(rupees: 150)])
    }

    @Test func notesThatOnlyDifferInCapitalsAreOne() {
        let stats = stats([entry(100, note: "Butter Chicken"), entry(150, note: "butter chicken "), entry(200, note: "Butter Chicken", day: Day(2026, 12, 2)),
                           entry(900, note: "Shoes"), entry(.refund, 50, note: "Butter chicken"), entry(20), entry(30, note: "Phone (2/6)"), entry(30, note: "Phone (3/6)")])
        let notes = stats.notes(in: december)
        #expect(notes.map(\.name) == ["Shoes", "Butter Chicken", "Phone", ""])
        #expect(notes.map(\.count) == [1, 3, 2, 1])
        #expect(notes.map(\.amount) == [900, 400, 60, 20].map { Money(rupees: $0) })
        #expect(stats.notes(in: december, mostOftenFirst: true).map(\.name) == ["Butter Chicken", "Phone", "Shoes", ""])
        #expect(stats.entries(in: december, of: notes[1].topic).count == 4)
        #expect(stats.total(in: .week(Day(2026, 11, 30)), of: notes[1].topic) == Money(rupees: 200))
    }

    @Test func onlyOneTopicGivesTheSameAmounts() {
        let all = stats(mixed + [entry(90, Self.snacks, note: "rice (1/3)")])
        for topic in [.category(Self.food.id), .category(Self.groceries.id), .noCategory, .fees, all.notes(in: december)[0].topic, .note("rice")] {
            let only = all.only(topic)
            #expect(only.total(in: december) == all.total(in: december, of: topic))
            #expect(only.total(in: december) != .zero)
            #expect(only.entries(in: december, of: topic) == all.entries(in: december, of: topic))
        }
    }

    @Test func entriesOfATopicAreNewestFirst() {
        let stats = stats([entry(1, Self.food, note: "old", day: Day(2026, 12, 1)), entry(2, Self.groceries, note: "late", hour: 22), entry(3, Self.food, note: "early", hour: 9),
                           entry(4, Self.home), entry(5, Self.food, day: Day(2026, 11, 30)), Sample.transfer(500, from: Sample.bank, to: Sample.savings, fee: 5),
                           Sample.transfer(700, from: Sample.bank, to: Sample.savings)])
        #expect(stats.entries(in: december, of: .category(Self.food.id)).map(\.note) == ["late", "early", "old"])
        #expect(stats.entries(in: december, of: .fees).map(\.amount) == [Money(rupees: 500)])
        #expect(stats.entries(in: december, of: .noCategory).isEmpty)
    }

    @Test func incomeHasItsOwnCategories() {
        let stats = stats([entry(.income, 60_000, Self.salary), entry(.income, 40), entry(500, Self.food), entry(.refund, 80, Self.food)], .income)
        #expect(stats.lines(in: december).map(\.topic) == [.category(Self.salary.id), .noCategory])
        #expect(stats.total(in: december) == Money(rupees: 60_040))
    }
}

@Suite struct YearTests {
    @Test func aYearListsEachMonthBetweenTheFirstEntryAndToday() {
        let ledger = Sample.ledger([Sample.spend(10, day: Day(2025, 11, 5)), Sample.spend(20, day: Day(2026, 3, 5))])
        #expect(ledger.months(in: 2025, today: Sample.today).map(\.month) == [Month(2025, 12), Month(2025, 11)])
        #expect(ledger.months(in: 2026, today: Sample.today).map(\.month.month) == Array((1...12).reversed()))
        #expect(ledger.months(in: 2026, today: Day(2026, 4, 1)).map(\.spent) == [0, 20, 0, 0].map { Money(rupees: $0) })
        #expect(ledger.months(in: 2024, today: Sample.today).isEmpty)
    }

    @Test func activityReachesFromTheFirstEntryToTodayOrLater() {
        #expect(Sample.ledger([]).activityDays(today: Sample.today) == Sample.today...Sample.today)
        #expect(Sample.ledger([Sample.spend(1, day: Day(2026, 1, 4)), Sample.spend(1, day: Day(2027, 1, 4))]).activityDays(today: Sample.today)
            == Day(2026, 1, 4)...Day(2027, 1, 4))
        let plan = EMIPlan(cardID: Sample.soloCard, purchasePrice: Money(rupees: 10), instalmentAmount: Money(rupees: 5), count: 2, firstDay: Day(2026, 12, 30),
                           purchaseDay: Day(2025, 12, 30), createdAt: Sample.at(9))
        #expect(Sample.ledger(plans: [plan]).activityDays(today: Sample.today).lowerBound == Day(2025, 12, 30))
    }

    @Test func weeksInAMonthNewestFirst() throws {
        let ledger = Sample.ledger([Sample.spend(10, day: Day(2026, 11, 30)), Sample.spend(20, day: Day(2026, 12, 6)), Sample.spend(40, day: Day(2026, 12, 7))])
        let december = try #require(ledger.months(in: 2026, today: Sample.today).first)
        #expect(december.weeks.map(\.days.lowerBound.day) == [28, 21, 14, 7, 1])
        #expect(december.weeks.map(\.spent) == [0, 0, 0, 40, 20].map { Money(rupees: $0) })
    }
}
