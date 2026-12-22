import Foundation
import Testing
@testable import MoneyCore

@Suite struct SpendingTests {
    let december = Month(2026, 12)

    @Test func billPaymentIsNotSpendingButItsFeeIs() {
        let ledger = Sample.ledger([Sample.spend(700, category: Sample.food),
                                    Sample.transfer(20_000, from: Sample.bank, to: Sample.soloCard, fee: 15)])
        #expect(ledger.spending(in: december).total == Money(rupees: 715))
        #expect(ledger.spending(in: december).byCategory[Sample.food] == Money(rupees: 700))
    }

    @Test func refundLowersItsCategoryInTheMonthItArrives() {
        let bought = Sample.spend(3_000, day: Day(2026, 11, 28), category: Sample.shoes)
        let refund = LedgerEntry(kind: .refund, day: Day(2026, 12, 3), createdAt: Sample.at(9), amount: Money(rupees: 3_000),
                                 accountID: Sample.bank, categoryID: Sample.shoes)
        let ledger = Sample.ledger([bought, refund, Sample.spend(5_000, category: Sample.shoes)])
        #expect(ledger.spending(in: Month(2026, 11)).total == Money(rupees: 3_000))
        #expect(ledger.spending(in: december).byCategory[Sample.shoes] == Money(rupees: 2_000))
        #expect(ledger.income(in: december) == .zero)
    }

    @Test func familySpendingIsKeptApart() {
        let ledger = Sample.ledger([Sample.spend(950, from: Sample.family), Sample.spend(100)])
        #expect(ledger.spending(in: december).total == Money(rupees: 100))
        #expect(ledger.spending(in: december, owner: .family).total == Money(rupees: 950))
    }

    @Test func homeTotals() {
        let ledger = Sample.ledger([], [
            Sample.confirmed(.account(Sample.bank), rupees: 80_000),
            Sample.confirmed(.account(Sample.family), rupees: 9_000),
            Sample.confirmed(.account(Sample.fund), rupees: 500_000),
            Sample.confirmed(.account(Sample.soloCard), rupees: 70_000),
        ])
        let totals = ledger.homeTotals(on: Sample.today)
        #expect(totals.inBank == Money(rupees: 80_000))
        #expect(totals.cardDues == Money(rupees: 30_000))
        #expect(totals.unconfirmedAccounts == [Sample.savings])
        #expect(totals.unconfirmedLines == [.limitGroup(Sample.shared)])
    }

    @Test func emiStillDueThisMonth() {
        let emi = EMIPlan(cardID: Sample.soloCard, purchasePrice: Money(rupees: 4_000), instalmentAmount: Money(rupees: 1_000),
                          count: 4, firstDay: Day(2026, 11, 28), purchaseDay: Day(2026, 11, 28), createdAt: Sample.at(9))
        let ledger = Sample.ledger(plans: [emi])
        #expect(ledger.emiStillDue(after: Sample.today) == Money(rupees: 1_000))
        #expect(ledger.emiStillDue(after: Day(2026, 12, 28)) == .zero)
    }
}

@Suite struct BudgetTests {
    func report(_ spent: Int64, emi: Money = .zero, day: Int, budget: Int64 = 80_000) -> BudgetReport? {
        BudgetReport(budget: Money(rupees: budget), spent: Money(rupees: spent), emiStillDue: emi, today: Day(2026, 12, day))
    }

    @Test func highAlertNearTheLimit() throws {
        let r = try #require(report(75_200, day: 23))
        #expect(r.left == Money(rupees: 4_800))
        #expect(r.daysLeft == 8)
        #expect(r.safePerDay == Money(rupees: 600))
        #expect(r.percent == 94)
        #expect(r.level == .highAlert)
    }

    @Test func countsEMIThatIsStillComing() throws {
        let r = try #require(report(50_000, emi: Money(rupees: 4_166, paise: 66), day: 10))
        #expect(r.left == Money(rupees: 25_833, paise: 34))
        #expect(r.safePerDay == Money(rupees: 1_230, paise: 15))
    }

    @Test func paceDecidesBetweenWatchAndOnTrack() {
        #expect(report(40_000, day: 10)?.level == .watch)
        #expect(report(40_000, day: 20)?.level == .onTrack)
        #expect(report(20_000, day: 1)?.level == .onTrack)
        #expect(report(72_000, day: 31)?.level == .highAlert)
    }

    @Test func overBudgetLastDayAndNoBudget() throws {
        let over = try #require(report(83_500, day: 23))
        #expect(over.left == Money(rupees: -3_500))
        #expect(over.safePerDay == .zero)
        #expect(over.level == .highAlert)
        let last = try #require(report(70_000, day: 31))
        #expect(last.daysLeft == 0)
        #expect(last.safePerDay == Money(rupees: 10_000))
        #expect(report(10, day: 5, budget: 0) == nil)
    }
}
