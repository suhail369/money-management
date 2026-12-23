import Foundation
import Testing
@testable import MoneyCore

@Suite struct BudgetPlanTests {
    let november = Month(2026, 11), december = Month(2026, 12), january = Month(2027, 1)

    @Test func holdsUntilALaterOneReplacesIt() {
        let plan = BudgetPlan([Budget(from: january, amount: Money(rupees: 60_000)), Budget(from: november, amount: Money(rupees: 50_000))])
        #expect(plan.amount(in: Month(2026, 10)) == nil)
        #expect(plan.amount(in: november) == Money(rupees: 50_000))
        #expect(plan.amount(in: december) == Money(rupees: 50_000))
        #expect(plan.amount(in: january) == Money(rupees: 60_000))
        #expect(plan.amount(in: Month(2027, 6)) == Money(rupees: 60_000))
    }

    @Test func zeroEndsItButEarlierMonthsKeepTheirs() {
        let plan = BudgetPlan([Budget(from: november, amount: Money(rupees: 50_000)), Budget(from: december, amount: .zero)])
        #expect(plan.amount(in: november) == Money(rupees: 50_000))
        #expect(plan.amount(in: december) == nil)
        #expect(plan.amount(in: january) == nil)
    }

    @Test func eachCategoryHasItsOwn() {
        let plan = BudgetPlan([Budget(from: november, amount: Money(rupees: 50_000)), Budget(Sample.food, from: december, amount: Money(rupees: 8_000))])
        #expect(plan.amount(Sample.food, in: december) == Money(rupees: 8_000))
        #expect(plan.amount(Sample.food, in: november) == nil)
        #expect(plan.amount(Sample.rent, in: december) == nil)
        #expect(plan.amount(in: december) == Money(rupees: 50_000))
    }
}

@Suite struct BudgetOverviewTests {
    let december = Month(2026, 12)
    let groceries = UUID(), eatingOut = UUID()

    var categories: CategoryTree {
        CategoryTree([
            MoneyCategory(id: Sample.food, name: "Food"), MoneyCategory(id: Sample.rent, name: "Rent"),
            MoneyCategory(id: groceries, name: "Groceries", parentID: Sample.food), MoneyCategory(id: eatingOut, name: "Eating out", parentID: Sample.food),
            MoneyCategory(name: "Salary", kind: .income),
        ])
    }

    func overview(_ entries: [LedgerEntry] = [], budgets: [(UUID?, Int64)] = [], plans: [EMIPlan] = [], on day: Day = Sample.today) -> BudgetOverview {
        BudgetOverview(ledger: Sample.ledger(entries, plans: plans), categories: categories,
                       plan: BudgetPlan(budgets.map { Budget($0.0, from: december, amount: Money(rupees: $0.1)) }), today: day)
    }

    @Test func aMainCategoryCountsWhatIsInsideIt() throws {
        let result = overview([Sample.spend(500, category: Sample.food), Sample.spend(1_000, category: groceries), Sample.spend(300, category: eatingOut)],
                              budgets: [(Sample.food, 4_000), (groceries, 2_000)])
        let food = try #require(result.lines.first)
        #expect(result.lines.map(\.id) == [Sample.food, Sample.rent])
        #expect(food.spent == Money(rupees: 1_800))
        #expect(food.report?.left == Money(rupees: 2_200))
        #expect(food.inside.map(\.id) == [groceries, eatingOut])
        #expect(food.inside.map(\.spent) == [Money(rupees: 1_000), Money(rupees: 300)])
        #expect(food.inside[0].report?.left == Money(rupees: 1_000))
        #expect(food.inside[1].report == nil)
        #expect(result.lines[1].report == nil)
    }

    @Test func spendingWithoutACategoryOnlyCountsInTheTotal() {
        let result = overview([Sample.spend(200), Sample.spend(700, category: Sample.rent), Sample.transfer(5_000, from: Sample.bank, to: Sample.savings, fee: 10)],
                              budgets: [(nil, 10_000)])
        #expect(result.total?.spent == Money(rupees: 910))
        #expect(result.withoutCategory == Money(rupees: 210))
    }

    @Test func familyAndOtherMonthsAreLeftOut() {
        let result = overview([Sample.spend(950, from: Sample.family, category: Sample.food), Sample.spend(400, day: Day(2026, 11, 30), category: Sample.food)],
                              budgets: [(nil, 10_000), (Sample.food, 1_000)])
        #expect(result.total?.spent == .zero)
        #expect(result.lines[0].spent == .zero)
    }

    @Test func instalmentsStillDueAreKeptBackInTheirCategoryToo() {
        let emi = EMIPlan(cardID: Sample.soloCard, purchasePrice: Money(rupees: 4_000), instalmentAmount: Money(rupees: 1_000), count: 4,
                          firstDay: Day(2026, 11, 28), purchaseDay: Day(2026, 11, 28), createdAt: Sample.at(9), categoryID: groceries)
        let result = overview([Sample.spend(500, category: groceries)], budgets: [(nil, 10_000), (Sample.food, 5_000), (groceries, 2_000)], plans: [emi])
        #expect(result.total?.left == Money(rupees: 8_500))
        #expect(result.lines[0].report?.left == Money(rupees: 3_500))
        #expect(result.lines[0].inside[0].report?.left == Money(rupees: 500))
        #expect(result.withoutCategory == .zero)
    }

    @Test func addsUpWhatIsPlannedPerCategory() {
        #expect(overview().planned == .zero)
        // Food's own budget already covers what is inside it.
        #expect(overview(budgets: [(Sample.food, 5_000), (groceries, 3_000), (Sample.rent, 20_000)]).planned == Money(rupees: 25_000))
        #expect(overview(budgets: [(groceries, 3_000), (eatingOut, 1_000), (Sample.rent, 20_000)]).planned == Money(rupees: 24_000))
    }

    @Test func namesTheCategoriesOnHighAlert() {
        let spends = [Sample.spend(950, category: groceries), Sample.spend(19_999, category: Sample.rent)]
        #expect(overview(spends, budgets: [(Sample.food, 5_000), (groceries, 1_000), (Sample.rent, 20_000)]).onHighAlert == [groceries, Sample.rent])
        #expect(overview(spends, budgets: [(Sample.food, 5_000)]).onHighAlert == [])
    }

    @Test func moneyBackNeverShowsAsLessThanNothingSpent() throws {
        let refund = LedgerEntry(kind: .refund, day: Sample.today, createdAt: Sample.at(9), amount: Money(rupees: 500), accountID: Sample.bank, categoryID: Sample.food)
        let report = try #require(overview([refund], budgets: [(Sample.food, 1_000)]).lines[0].report)
        #expect(report.percent == 0)
        #expect(report.left == Money(rupees: 1_500))
        #expect(report.level == .onTrack)
    }
}
