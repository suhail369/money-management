import Foundation
import Testing
@testable import MoneyCore

@Suite struct ReportTests {
    typealias S = StatsTests
    let stats = StatsTests(), december = Period.month(Month(2026, 12))

    func report(_ entries: [LedgerEntry], _ period: Period? = nil, plans: [EMIPlan] = [], checkpoints: [Checkpoint] = [], accounts: [Account] = Sample.accounts,
                budgets: [Budget] = [], today: Day = Sample.today, withEntries: Bool = true, withBalances: Bool = true) -> Report {
        Report(on: period ?? december, ledger: Ledger(accounts: accounts, groups: Sample.groups, entries: entries, checkpoints: checkpoints, plans: plans),
               categories: S.tree, budgets: BudgetPlan(budgets), today: today, withEntries: withEntries, withBalances: withBalances)
    }

    @Test(arguments: [Period.month(Month(2026, 12)), .year(2026), .week(Day(2026, 12, 21)), .dates(Day(2026, 11, 30), Day(2026, 12, 6))])
    func hasTheSameNumbersAsStatsAndItsEntriesAddUp(_ period: Period) {
        let report = report(stats.mixed, period), spending = stats.stats(stats.mixed), income = stats.stats(stats.mixed, .income)
        #expect(report.spent == spending.total(in: period))
        #expect(report.received == income.total(in: period))
        #expect(report.leftOver == report.received - report.spent)
        #expect(report.spending == spending.lines(in: period))
        #expect(report.income == income.lines(in: period))
        #expect(report.days.map(\.spent).sum() == report.spent)
        #expect(report.days.map(\.received).sum() == report.received)
        #expect(report.paid.map { $0.accounts + $0.cards } == report.spent)
    }

    @Test func familyIsLeftOutAndTheReportKnows() {
        let family = report(stats.mixed)
        #expect(family.leavesOutFamily)
        #expect(family.days.flatMap(\.entries).allSatisfy { $0.accountID != Sample.family })
        #expect(!report([stats.entry(100, S.food)], withBalances: false).leavesOutFamily)
        // Its balance is missing from the list of balances, also in a month without family entries.
        #expect(report([stats.entry(100, S.food)]).leavesOutFamily)
    }

    @Test func somethingBoughtOnEMIIsListedButOnlyItsInstalmentsAreSpending() {
        let plan = EMIPlan(cardID: Sample.soloCard, purchasePrice: Money(rupees: 6_000), instalmentAmount: Money(rupees: 1_000), count: 6,
                           firstDay: Day(2026, 12, 5), purchaseDay: Day(2026, 12, 2), createdAt: Sample.at(9, day: 2), categoryID: S.shoes.id, note: "Boots")
        let report = report(plan.missingEntries(posted: [], through: Sample.today), plans: [plan])
        #expect(report.days.flatMap(\.entries).map(\.amount) == [Money(rupees: 1_000), Money(rupees: 6_000)])
        #expect(report.spent == Money(rupees: 1_000))
        #expect(report.days.map(\.spent).sum() == report.spent)
    }

    @Test func onlyAMonthHasABudget() {
        let budgets = [Budget(from: Month(2026, 10), amount: Money(rupees: 8_000))], entries = [stats.entry(2_000, S.food), stats.entry(4_000, S.home)]
        #expect(report(entries, budgets: budgets).budget == Money(rupees: 8_000))
        #expect(report(entries, budgets: budgets).budgetPercent == 75)
        #expect(report(entries, .year(2026), budgets: budgets).budget == nil)
        #expect(report(entries).budgetPercent == nil)
        #expect(report(entries, .month(Month(2026, 9)), budgets: budgets).budget == nil)
        #expect(report([stats.entry(.refund, 500, S.food)], budgets: budgets).budgetPercent == 0)
    }

    @Test func columnsEndWithTheChosenMonthOrWeekAndAYearShowsItsMonths() {
        let entries = [stats.entry(100), stats.entry(300, day: Day(2026, 11, 2)), stats.entry(50, day: Day(2026, 2, 2)), stats.entry(70, day: Day(2025, 12, 31))]
        let month = report(entries, .month(Month(2026, 11))).columns
        #expect(month.map(\.period) == (0..<12).map { .month(Month(2025, 12).adding($0)) })
        #expect(month.first?.amount == Money(rupees: 70))
        #expect(month.last?.amount == Money(rupees: 300))
        let year = report(entries, .year(2026)).columns
        #expect(year.map(\.period) == (1...12).map { .month(Month(2026, $0)) })
        #expect(year.map(\.amount).sum() == Money(rupees: 450))
        let week = report([stats.entry(100), stats.entry(40, day: Day(2026, 12, 14))], .week(Day(2026, 12, 21))).columns
        #expect(week.count == 12)
        #expect(week.suffix(2).map(\.amount) == [Money(rupees: 40), Money(rupees: 100)])
        #expect(report(entries, .dates(Day(2026, 11, 1), Sample.today)).columns.isEmpty)
        // One column has nothing to be compared with.
        #expect(report([stats.entry(100)]).columns.isEmpty)
    }

    @Test func listsTheTenBiggestNotes() {
        let entries = (1...14).map { stats.entry(Int64($0 * 10), S.food, note: "Note \($0)") }
        #expect(report(entries).notes.map(\.name) == (5...14).reversed().map { "Note \($0)" })
        // Entries without a note say nothing here.
        #expect(report([stats.entry(500), stats.entry(20, note: "Tea")]).notes.map(\.name) == ["Tea"])
    }

    @Test func saysHowFarAPeriodThatIsNotOverGoes() {
        #expect(report([stats.entry(100)]).upTo == Sample.today)
        // An entry dated ahead is in the totals too.
        #expect(report([stats.entry(100, day: Day(2026, 12, 28))]).upTo == Day(2026, 12, 28))
        #expect(report([stats.entry(100, day: Day(2026, 11, 28))], .month(Month(2026, 11))).upTo == nil)
        #expect(report([stats.entry(100)], today: Day(2026, 12, 31)).upTo == nil)
    }

    @Test func paidFromIsLeftOutWithoutCards() {
        #expect(report([stats.entry(100)], accounts: [Sample.accounts[0]]).paid == nil)
        #expect(report([stats.entry(100)]).paid?.accounts == Money(rupees: 100))
    }

    @Test func balancesAreThoseOfTodayAndMatchHome() throws {
        let checkpoints = [Sample.confirmed(.account(Sample.bank), rupees: 5_000), Sample.confirmed(.account(Sample.fund), rupees: 900),
                           Sample.confirmed(.account(Sample.soloCard), rupees: 70_000), Sample.confirmed(.limitGroup(Sample.shared), rupees: 150_000),
                           Sample.confirmed(.account(Sample.family), rupees: 1)]
        let ledger = Sample.ledger([], checkpoints), home = ledger.homeTotals(on: Sample.today)
        let balances = try #require(report([stats.entry(100, day: Day(2026, 11, 3))], .month(Month(2026, 11)), checkpoints: checkpoints).balances)
        #expect(balances.inBank == home.inBank)
        #expect(balances.cardDues == home.cardDues)
        #expect(balances.accounts.map(\.name) == ["Main Bank", "Second Bank"])
        #expect(balances.accounts.map(\.amount) == [Money(rupees: 5_000), nil])
        #expect(balances.others.map(\.name) == ["Fund"])
        #expect(balances.cards.map(\.name) == ["Solo Card", "Shared"])
        #expect(balances.cards.map(\.amount) == [Money(rupees: 30_000), Money(rupees: 50_000)])
        #expect(balances.cards.last?.line?.left == Money(rupees: 150_000))
    }

    @Test func aHiddenAccountHasNoBalanceButItsEntriesCount() {
        var accounts = Sample.accounts
        accounts[1].isHidden = true
        accounts[4].isHidden = true
        let report = report([stats.entry(100, S.food, from: Sample.savings), stats.entry(50, S.food, from: Sample.soloCard)], accounts: accounts)
        #expect(report.spent == Money(rupees: 150))
        #expect(report.balances?.accounts.map(\.name) == ["Main Bank"])
        #expect(report.balances?.cards.map(\.name) == ["Shared"])
    }

    @Test func leavesOutWhatIsSwitchedOff() {
        let report = report(stats.mixed, withEntries: false, withBalances: false)
        #expect(report.days.isEmpty)
        #expect(report.balances == nil)
        #expect(report.spent > .zero)
    }

    @Test func knowsAPeriodWithNothingInIt() {
        let ledger = Sample.ledger([stats.entry(100, S.food), stats.entry(5, from: Sample.family, hour: 9), stats.entry(5, day: Day(2026, 10, 1), from: Sample.family)])
        #expect(ledger.hasOwnActivity(in: december))
        #expect(!ledger.hasOwnActivity(in: .month(Month(2026, 11))))
        #expect(!ledger.hasOwnActivity(in: .month(Month(2026, 10))))
        #expect(Sample.ledger([Sample.transfer(500, from: Sample.bank, to: Sample.savings)]).hasOwnActivity(in: december))
    }

    @Test func theFileNameHasThePeriodAndNothingPersonal() {
        #expect(Report.fileName(december) == "2026-12 MyMoney report.pdf")
        #expect(Report.fileName(.year(2026)) == "2026 MyMoney report.pdf")
        #expect(Report.fileName(.week(Day(2026, 12, 21))) == "2026-12-21 to 2026-12-27 MyMoney report.pdf")
        #expect(Report.fileName(.dates(Day(2026, 12, 4), Day(2026, 12, 4))) == "2026-12-04 MyMoney report.pdf")
    }
}
