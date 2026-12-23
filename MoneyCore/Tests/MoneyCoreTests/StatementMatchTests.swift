import Foundation
import Testing
@testable import MoneyCore

@Suite struct StatementMatchTests {
    /// Rows as `day: rupees`, below zero for money out. Row 1 is the first.
    private func statement(_ rows: [(day: Int, rupees: Int64)], from first: Int? = nil, to last: Int? = nil) -> Statement {
        let rows = rows.enumerated().map { Statement.Row(id: $0.offset + 1, day: Day(2026, 12, $0.element.day), text: "ROW \($0.offset + 1)", amount: Money(rupees: $0.element.rupees), balance: nil) }
        return Statement(rows: rows, problems: [], firstDay: first.map { Day(2026, 12, $0) } ?? rows.map(\.day).min()!, lastDay: last.map { Day(2026, 12, $0) } ?? rows.map(\.day).max()!,
                         lastBalance: nil, gaps: 0)
    }

    private func spend(_ rupees: Int64, _ day: Int, from account: UUID = Sample.bank) -> LedgerEntry { Sample.spend(rupees, from: account, day: Day(2026, 12, day)) }

    private func match(_ statement: Statement, _ entries: [LedgerEntry], in account: UUID = Sample.bank, plans: [EMIPlan] = [], apart: Set<StatementMatch.Link> = []) -> StatementMatch {
        StatementMatch(statement, accountID: account, ledger: Sample.ledger(entries, plans: plans), apart: apart)
    }

    @Test func rowsAndEntriesFindEachOther() {
        let tea = spend(40, 5), shoes = spend(900, 9), other = spend(75, 9, from: Sample.savings)
        let result = match(statement([(5, -40), (9, -900), (12, -18), (12, 45_000)]), [tea, shoes, other, spend(640, 10)])
        #expect(result.missing.map(\.id) == [4, 3])
        #expect(result.extra.map(\.amount) == [Money(rupees: 640)])
        #expect(result.pairs.map(\.entry) == [shoes, tea])
        #expect(result.pairs.map(\.days) == [0, 0])
    }

    @Test func directionAndPaiseMatter() {
        let gift = LedgerEntry(kind: .income, day: Day(2026, 12, 5), createdAt: Sample.at(9), amount: Money(rupees: 40), accountID: Sample.bank)
        let refund = LedgerEntry(kind: .refund, day: Day(2026, 12, 5), createdAt: Sample.at(9), amount: Money(rupees: 60), accountID: Sample.bank)
        let result = match(statement([(5, -40), (5, 60)]), [gift, refund])
        #expect(result.missing.map(\.id) == [1])
        #expect(result.extra == [gift])
        let nearly = LedgerEntry(kind: .expense, day: Day(2026, 12, 5), createdAt: Sample.at(9), amount: Money(rupees: 40, paise: 1), accountID: Sample.bank)
        #expect(match(statement([(5, -40)]), [nearly]).pairs.isEmpty)
    }

    @Test func twoEqualPaymentsNeedTwoEntries() {
        let one = match(statement([(5, -100), (5, -100)]), [spend(100, 5)])
        #expect(one.pairs.count == 1 && one.missing.count == 1)
        let two = match(statement([(5, -100), (5, -100)]), [spend(100, 5), spend(100, 5)])
        #expect(two.pairs.count == 2 && two.missing.isEmpty && two.extra.isEmpty)
    }

    @Test func theDayCanDifferByAWeek() {
        #expect(match(statement([(1, -5), (12, -100), (20, -5)]), [spend(100, 5)]).pairs.map(\.days) == [7])
        #expect(match(statement([(1, -5), (12, -100), (20, -5)]), [spend(100, 19)]).pairs.map(\.days) == [-7])
        #expect(match(statement([(1, -5), (12, -100), (20, -5)]), [spend(100, 4)]).pairs.isEmpty)
    }

    @Test func theClosestDayWins() {
        let early = spend(100, 5), late = spend(100, 9)
        let result = match(statement([(1, -5), (9, -100), (20, -5)]), [early, late])
        #expect(result.pairs.map(\.entry) == [late])
        #expect(result.extra == [early])
    }

    @Test func asManyPairsAsPossible() {
        // Taking the closest one first would leave the row of the 6th alone.
        let result = match(statement([(1, -5), (3, -100), (11, -100), (20, -5)]), [spend(100, 4), spend(100, 8), spend(100, 1)])
        #expect(result.pairs.map(\.row.id).sorted() == [2, 3])
        let tight = match(statement([(1, -5), (6, -100), (13, -100), (20, -5)]), [spend(100, 6), spend(100, 1)])
        #expect(tight.pairs.count == 2)
        #expect(tight.pairs.first { $0.row.id == 2 }?.entry.day == Day(2026, 12, 1))
    }

    @Test func entriesJustOutsideThePeriodComeSecond() {
        let before = Sample.spend(100, day: Day(2026, 11, 30)), after = spend(200, 22)
        let result = match(statement([(2, -100), (20, -200)]), [before, after])
        #expect(result.missing.isEmpty && result.extra.isEmpty && result.pairs.count == 2)
        // Inside comes first, even when it is further away.
        let inside = spend(100, 7)
        #expect(match(statement([(2, -100), (20, -5)]), [before, inside]).pairs.map(\.entry) == [inside])
        // More than 3 days away it says nothing about this statement.
        let far = match(statement([(2, -100), (20, -5)]), [Sample.spend(100, day: Day(2026, 11, 28))])
        #expect(far.pairs.isEmpty && far.extra.isEmpty)
    }

    @Test func bothSidesOfATransfer() {
        let move = Sample.transfer(500, from: Sample.bank, to: Sample.savings, day: Day(2026, 12, 5))
        #expect(match(statement([(5, -500)]), [move]).pairs.map(\.entry) == [move])
        #expect(match(statement([(5, 500)]), [move], in: Sample.savings).pairs.map(\.entry) == [move])
        #expect(match(statement([(5, 500)]), [move]).pairs.isEmpty)
    }

    @Test func aFeeIsInTheAmountOrOnItsOwn() {
        let move = Sample.transfer(500, from: Sample.bank, to: Sample.savings, fee: 6, day: Day(2026, 12, 5))
        #expect(match(statement([(5, -506)]), [move]).missing.isEmpty)
        let apart = match(statement([(5, -500), (6, -6)]), [move])
        #expect(apart.missing.isEmpty && apart.extra.isEmpty)
        #expect(apart.pairs.map(\.entry) == [move, move])
        // The fee can come later, on another statement.
        let alone = match(statement([(5, -500), (6, -7)]), [move])
        #expect(alone.missing.map(\.id) == [2] && alone.extra.isEmpty)
        // The other bank never sees it.
        #expect(match(statement([(5, 500)]), [move], in: Sample.savings).missing.isEmpty)
    }

    @Test func aCardWithEMI() {
        let plan = EMIPlan(cardID: Sample.soloCard, purchasePrice: Money(rupees: 6_000), instalmentAmount: Money(rupees: 1_000), count: 6, firstDay: Day(2026, 12, 10), purchaseDay: Day(2026, 12, 2),
                           createdAt: Sample.at(9, day: 2))
        let paid = plan.missingEntries(posted: [], through: Sample.today)
        #expect(paid.count == 1)
        let result = match(statement([(3, -6_000), (12, -1_000)]), paid, in: Sample.soloCard, plans: [plan])
        #expect(result.missing.isEmpty && result.extra.isEmpty && result.pairs.count == 2)
    }

    @Test func aPairCanBeSplit() {
        let tea = spend(100, 5), cake = spend(100, 8)
        let rows = statement([(1, -5), (5, -100), (20, -5)])
        #expect(match(rows, [tea, cake]).pairs.map(\.entry) == [tea])
        let once = match(rows, [tea, cake], apart: [.init(rowID: 2, entryID: tea.id)])
        #expect(once.pairs.map(\.entry) == [cake] && once.extra == [tea])
        let twice = match(rows, [tea, cake], apart: [.init(rowID: 2, entryID: tea.id), .init(rowID: 2, entryID: cake.id)])
        #expect(twice.pairs.isEmpty && twice.missing.map(\.id) == [3, 2, 1])
    }

    /// The first of four weekly payments was forgotten, and the last isn't processed yet.
    @Test func weeklyPaymentsAreNotShiftedByAWeek() {
        let weekly = [15, 22, 29].map { spend(1_000, $0) }
        let result = match(statement([(8, -1_000), (15, -1_000), (22, -1_000)], to: 29), weekly)
        #expect(result.missing.map(\.id) == [1] && result.extra == [weekly[2]])
        #expect(result.pairs.map(\.days) == [0, 0])
    }

    /// The bank has each daily payment a day later, so the first is from before the statement.
    @Test func dailyPaymentsCanAllBeADayLate() {
        let daily = (4...19).map { spend(40, $0) }
        let result = match(statement((5...20).map { ($0, -40) }), daily)
        #expect(result.missing.isEmpty && result.extra.isEmpty && result.pairs.count == 16)
    }

    @Test func anEntryFromTheSameDaysIsPreferred() {
        let before = spend(100, 4), inside = spend(100, 7)
        #expect(match(statement([(5, -100), (20, -5)]), [before, inside]).pairs.map(\.entry) == [inside])
    }

    /// The same amount every week, where a chain of worse pairs would fit too.
    @Test func splittingAPairLeavesTheOthersAlone() {
        let weekly = [1, 8, 15, 22].map { spend(1_000, $0) }
        let rows = statement([(3, -1_000), (8, -1_000), (15, -1_000)], to: 22)
        #expect(match(rows, weekly).pairs.map(\.days) == [2, 0, 0])
        let split = match(rows, weekly, apart: [.init(rowID: 1, entryID: weekly[0].id)])
        #expect(split.pairs.map(\.days) == [0, 0])
        // The entry of the 1st is from before the statement, so it isn't listed.
        #expect(split.missing.map(\.id) == [1] && split.extra == [weekly[3]])
        // Adding the row then pairs it with the new entry.
        let added = match(rows, weekly + [spend(1_000, 3)], apart: [.init(rowID: 1, entryID: weekly[0].id)])
        #expect(added.pairs.map(\.days) == [0, 0, 0] && added.missing.isEmpty)
    }

    @Test func splittingATransferFreesItsFeeToo() {
        let move = Sample.transfer(500, from: Sample.bank, to: Sample.savings, fee: 6, day: Day(2026, 12, 5)), rows = statement([(5, -500), (6, -6)])
        let split = match(rows, [move], apart: [.init(rowID: 1, entryID: move.id)])
        #expect(split.missing.map(\.id) == [2, 1] && split.extra == [move])
        let onlyFee = match(rows, [move], apart: [.init(rowID: 2, entryID: move.id)])
        #expect(onlyFee.missing.map(\.id) == [2] && onlyFee.extra.isEmpty)
    }

    @Test func pairsOnOtherDaysComeFirst() {
        let result = match(statement([(3, -10), (5, -20), (9, -30)]), [spend(10, 3), spend(20, 4), spend(30, 9)])
        #expect(result.pairs.map(\.row.id) == [2, 3, 1])
    }

    @Test func aFileForAnotherAccountIsNoticed() {
        let rows = statement((1...10).map { ($0, -Int64($0 * 10)) })
        #expect(match(rows, (1...10).map { spend(Int64($0) * 7, $0) }).seemsWrong)
        #expect(!match(rows, (1...10).map { spend(Int64($0) * 10, $0) }).seemsWrong)
        // Nothing to compare with yet.
        #expect(!match(rows, [spend(3, 3)]).seemsWrong)
    }

    @Test func aRowBecomesAnEntry() {
        let ledger = Sample.ledger(), rows = statement([(5, -40), (6, 500)]).rows
        #expect(rows.map(\.kinds) == [[.expense, .transfer], [.income, .refund, .transfer]])
        #expect(ledger.kind(of: rows[0], accountID: Sample.bank) == .expense)
        #expect(ledger.kind(of: rows[1], accountID: Sample.bank) == .income)
        // Money that comes in on a card is usually its bill being paid.
        #expect(ledger.kind(of: rows[1], accountID: Sample.soloCard) == .transfer)

        let spend = ledger.draft(rows[0], as: .expense, accountID: Sample.bank)
        #expect(spend.day == Day(2026, 12, 5) && spend.amount == Money(rupees: 40) && spend.accountID == Sample.bank && spend.toAccountID == nil)
        #expect(spend.details == "ROW 1" && spend.note.isEmpty && spend.categoryID == nil)
        let cash = ledger.draft(rows[0], as: .transfer, accountID: Sample.bank)
        #expect(cash.accountID == Sample.bank && cash.toAccountID == nil)
        let paid = ledger.draft(rows[1], as: .transfer, accountID: Sample.soloCard)
        #expect(paid.accountID == nil && paid.toAccountID == Sample.soloCard && paid.amount == Money(rupees: 500))
    }

    @Test func daysAreGroupedForTheLists() {
        let result = match(statement([(5, -1), (5, 2), (9, -3)]), [spend(60, 6), spend(70, 6), spend(80, 8)])
        #expect(result.missingDays.map(\.day) == [Day(2026, 12, 9), Day(2026, 12, 5)])
        #expect(result.missingDays.map { $0.rows.map(\.id) } == [[3], [2, 1]])
        #expect(result.extraDays.map(\.day) == [Day(2026, 12, 8), Day(2026, 12, 6)])
        #expect(result.extraDays.map(\.spent) == [Money(rupees: 80), Money(rupees: 130)])
    }

    /// Many small payments with only a few different amounts, as in real life, some of them forgotten and some late at the bank.
    @Test(arguments: 1...20) func exactlyWhatWasForgottenIsMissing(seed: Int) {
        var random = Steps(state: UInt64(seed))
        let all = (0..<200).map { _ in spend(Int64([10, 20, 20, 50, 100].randomElement(using: &random)!), Int.random(in: 1...22, using: &random)) }
        let known = all.filter { _ in Int.random(in: 0..<10, using: &random) > 0 }
        let rows = all.map { entry in (day: entry.day.day + Int.random(in: 0...3, using: &random), rupees: -entry.amount.paise / 100) }
        let result = match(statement(rows, from: 1, to: 25), known)
        #expect(result.missing.count == all.count - known.count)
        #expect(result.missing.map(\.amount).sum() == known.map(\.amount).sum() - all.map(\.amount).sum())
        #expect(result.extra.isEmpty)
        #expect(Set(result.pairs.map(\.row.id)).count == known.count && Set(result.pairs.map(\.entry.id)).count == known.count)
        #expect(result.pairs.allSatisfy { abs($0.days) <= 7 && $0.row.amount == -$0.entry.amount })
    }

    private struct Steps: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    @Test func tenYearsOfTheSamePaymentIsQuick() {
        let days = (0..<3_000).map { Day(2018, 1, 1).adding(days: $0) }
        let rows = days.enumerated().map { Statement.Row(id: $0.offset, day: $0.element, text: "", amount: Money(rupees: -10), balance: nil) }
        let long = Statement(rows: rows, problems: [], firstDay: days.first!, lastDay: days.last!, lastBalance: nil, gaps: 0)
        let start = ContinuousClock.now
        #expect(match(long, days.map { Sample.spend(10, day: $0) }).pairs.allSatisfy { $0.days == 0 })
        #expect(ContinuousClock.now - start < .seconds(20))
    }
}
