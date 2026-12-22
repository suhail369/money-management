import Foundation
import Testing
@testable import MoneyCore

@Suite struct CardTests {
    let solo = CreditLine.ID.account(Sample.soloCard)
    let tomorrow = Day(2026, 12, 24)
    let confirmed = Sample.confirmed(.account(Sample.soloCard), rupees: 70_000)

    @Test func neverConfirmedIsUnknown() {
        #expect(Sample.ledger().creditLine(solo, on: Sample.today) == nil)
    }

    @Test func spendBillAndRefundMoveTheLimit() throws {
        var entries: [LedgerEntry] = []
        func used() throws -> Money { try #require(Sample.ledger(entries, [confirmed]).creditLine(solo, on: tomorrow)).used }
        #expect(try used() == Money(rupees: 30_000))
        entries.append(Sample.spend(5_000, from: Sample.soloCard, day: tomorrow))
        #expect(try used() == Money(rupees: 35_000))
        entries.append(Sample.transfer(20_000, from: Sample.bank, to: Sample.soloCard, day: tomorrow))
        #expect(try used() == Money(rupees: 15_000))
        entries.append(LedgerEntry(kind: .refund, day: tomorrow, createdAt: Sample.at(9, day: 24),
                                   amount: Money(rupees: 1_000), accountID: Sample.soloCard))
        let line = try #require(Sample.ledger(entries, [confirmed]).creditLine(solo, on: tomorrow))
        #expect(line.used == Money(rupees: 14_000))
        #expect(line.left == Money(rupees: 86_000))
        #expect(line.dues == Money(rupees: 14_000))
    }

    @Test func fourCardsShareOneLimit() throws {
        let group = Sample.confirmed(.limitGroup(Sample.shared), rupees: 191_500)
        let ledger = Sample.ledger([Sample.spend(1_000, from: Sample.cardA, day: tomorrow),
                                    Sample.spend(2_000, from: Sample.cardD, day: tomorrow)], [group])
        let line = try #require(ledger.creditLine(.limitGroup(Sample.shared), on: tomorrow))
        #expect(line.limit == Money(rupees: 200_000))
        #expect(line.used == Money(rupees: 11_500))
        #expect(line.left == Money(rupees: 188_500))
        #expect(ledger.creditLineIDs == [solo, .limitGroup(Sample.shared)])
    }

    @Test func cardInsideAGroupCanTrackItsOwnDues() {
        let owed = Sample.confirmed(.cardOwed(Sample.cardA), rupees: 4_000)
        let ledger = Sample.ledger([Sample.spend(500, from: Sample.cardA, day: tomorrow)], [owed])
        #expect(ledger.amountOwed(onGroupedCard: Sample.cardA, on: tomorrow) == Money(rupees: 4_500))
        #expect(ledger.amountOwed(onGroupedCard: Sample.cardB, on: tomorrow) == nil)
    }

    func plan(price: Int64, each: Money, count: Int, start: Day, created: Date) -> EMIPlan {
        EMIPlan(cardID: Sample.soloCard, purchasePrice: Money(rupees: price), instalmentAmount: each, count: count,
                firstDay: start, purchaseDay: start, createdAt: created, note: "Refrigerator")
    }

    @Test func noCostEMIBlocksFullPriceOnce() throws {
        let emi = plan(price: 25_000, each: Money(rupees: 4_166, paise: 66), count: 6, start: tomorrow, created: Sample.at(9, day: 24))
        #expect(emi.instalments.map(\.amount).sum() == Money(rupees: 25_000))
        #expect(emi.instalments.last?.amount == Money(rupees: 4_166, paise: 70))
        for month in 0..<6 {
            let day = tomorrow.adding(months: month)
            let posted = emi.missingEntries(posted: [], through: day)
            #expect(posted.count == month + 1)
            let line = try #require(Sample.ledger(posted, [confirmed], plans: [emi]).creditLine(solo, on: day))
            #expect(line.used == Money(rupees: 55_000))
            #expect(line.dues == Money(rupees: 30_000) + posted.map(\.amount).sum())
        }
    }

    @Test func fiveOfSixDone() throws {
        let start = Day(2026, 8, 23)
        let emi = plan(price: 25_000, each: Money(rupees: 4_166, paise: 66), count: 6, start: start, created: Sample.at(9, day: 1))
        let posted = emi.missingEntries(posted: [], through: Sample.today)
        #expect(posted.count == 5)
        let line = try #require(Sample.ledger(posted, [confirmed], plans: [emi]).creditLine(solo, on: Sample.today))
        #expect(line.used == Money(rupees: 30_000))
        #expect(line.emiToCome == Money(rupees: 4_166, paise: 70))
        #expect(line.dues == Money(rupees: 25_833, paise: 30))
    }

    @Test func interestIsAddedAsInstalmentsPost() throws {
        let emi = plan(price: 60_000, each: Money(rupees: 5_415), count: 12, start: tomorrow, created: Sample.at(9, day: 24))
        #expect(emi.instalments.map(\.interest).sum() == Money(rupees: 4_980))
        let end = tomorrow.adding(months: 11)
        let line = try #require(Sample.ledger(emi.missingEntries(posted: [], through: end), [confirmed], plans: [emi])
            .creditLine(solo, on: end))
        #expect(line.used == Money(rupees: 30_000 + 64_980))
        #expect(line.emiToCome == .zero)
    }

    @Test(arguments: [(22, 30_000), (24, 55_000)] as [(Int, Int64)])
    func turningAPurchaseIntoEMILeavesTheLimitAlone(purchasedOn day: Int, expected: Int64) throws {
        let purchase = Sample.spend(25_000, from: Sample.soloCard, day: Day(2026, 12, day), created: Sample.at(9, day: day))
        let later = Day(2026, 12, 26)
        let before = try #require(Sample.ledger([purchase], [confirmed]).creditLine(solo, on: later)).used
        let emi = EMIPlan(converting: purchase, instalmentAmount: Money(rupees: 4_166, paise: 66), count: 6, firstDay: Day(2027, 1, 5))
        let after = try #require(Sample.ledger([], [confirmed], plans: [emi]).creditLine(solo, on: later)).used
        #expect(before == Money(rupees: expected))
        #expect(after == before)
    }

    @Test func instalmentsFromThe31st() {
        let emi = plan(price: 4_000, each: Money(rupees: 1_000), count: 4, start: Day(2027, 1, 31), created: Sample.at(9))
        #expect(emi.instalments.map(\.day) == [Day(2027, 1, 31), Day(2027, 2, 28), Day(2027, 3, 31), Day(2027, 4, 30)])
    }

    @Test func postingTwiceAddsNothing() {
        let emi = plan(price: 4_000, each: Money(rupees: 1_000), count: 4, start: Day(2026, 11, 1), created: Sample.at(9))
        let first = emi.missingEntries(posted: [], through: Sample.today)
        #expect(first.count == 2)
        #expect(emi.missingEntries(posted: first, through: Sample.today).isEmpty)
        #expect(first.map(\.id) == emi.missingEntries(posted: [], through: Sample.today).map(\.id))
    }
}
