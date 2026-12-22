import Foundation
import Testing
@testable import MoneyCore

@Suite struct BalanceTests {
    let confirmed = Sample.confirmed(.account(Sample.bank), rupees: 40_000)

    @Test func neverConfirmedIsUnknownNotZero() {
        #expect(Sample.ledger([Sample.spend(100)]).balance(of: Sample.bank, on: Sample.today) == nil)
    }

    @Test func earlierSpendAddedLateIsAlreadyInTheBalance() {
        let late = Sample.spend(500, day: Day(2026, 12, 22), created: Sample.at(10, day: 24))
        let ledger = Sample.ledger([late], [confirmed])
        #expect(ledger.balance(of: Sample.bank, on: Day(2026, 12, 24)) == Money(rupees: 40_000))
    }

    @Test func sameDayDependsOnWhenItWasAdded() {
        let before = Sample.spend(640, created: Sample.at(13)), after = Sample.spend(640, created: Sample.at(21))
        #expect(Sample.ledger([before], [confirmed]).balance(of: Sample.bank, on: Sample.today) == Money(rupees: 40_000))
        #expect(Sample.ledger([before], [confirmed]).needsInclusionAnswer(before, side: .from) == false)
        #expect(Sample.ledger([after], [confirmed]).balance(of: Sample.bank, on: Sample.today) == Money(rupees: 39_360))
        #expect(Sample.ledger([after], [confirmed]).needsInclusionAnswer(after, side: .from))
    }

    @Test func answerSettlesASameDaySpend() {
        var lunch = Sample.spend(640, created: Sample.at(21))
        lunch.fromChoice = InclusionChoice(checkpointID: confirmed.id, isIncluded: true)
        let ledger = Sample.ledger([lunch], [confirmed])
        #expect(ledger.balance(of: Sample.bank, on: Sample.today) == Money(rupees: 40_000))
        #expect(ledger.needsInclusionAnswer(lunch, side: .from) == false)
    }

    @Test func futureEntryWaitsForItsDay() {
        let ledger = Sample.ledger([Sample.spend(500, day: Day(2026, 12, 26), created: Sample.at(9, day: 1))], [confirmed])
        #expect(ledger.balance(of: Sample.bank, on: Sample.today) == Money(rupees: 40_000))
        #expect(ledger.balance(of: Sample.bank, on: Day(2026, 12, 26)) == Money(rupees: 39_500))
    }

    @Test func importedEntriesUpToTheConfirmedDayAreIncluded() {
        var imported = Sample.spend(999, created: Sample.at(23))
        imported.isImported = true
        let ledger = Sample.ledger([imported], [confirmed])
        #expect(ledger.balance(of: Sample.bank, on: Sample.today) == Money(rupees: 40_000))
        #expect(ledger.needsInclusionAnswer(imported, side: .from) == false)
    }

    @Test func billTheBankProcessedButTheCardHasNot() {
        let card = Sample.confirmed(.account(Sample.soloCard), rupees: 50_000)
        var bill = Sample.transfer(30_000, from: Sample.bank, to: Sample.soloCard, day: Day(2026, 12, 22),
                                   created: Sample.at(9, day: 22))
        bill.toChoice = InclusionChoice(checkpointID: card.id, isIncluded: false)
        let ledger = Sample.ledger([bill], [confirmed, card])
        #expect(ledger.balance(of: Sample.bank, on: Sample.today) == Money(rupees: 40_000))
        #expect(ledger.creditLine(.account(Sample.soloCard), on: Sample.today)?.used == Money(rupees: 20_000))
    }

    @Test func choiceForAnOldCheckpointIsForgotten() {
        var bill = Sample.spend(1_000, day: Day(2026, 12, 20))
        let old = Sample.confirmed(.account(Sample.bank), rupees: 50_000, day: 21)
        bill.fromChoice = InclusionChoice(checkpointID: old.id, isIncluded: false)
        #expect(Sample.ledger([bill], [old]).balance(of: Sample.bank, on: Sample.today) == Money(rupees: 49_000))
        #expect(Sample.ledger([bill], [old, confirmed]).balance(of: Sample.bank, on: Sample.today) == Money(rupees: 40_000))
    }

    @Test func incomeRefundAndTransferWithFee() {
        let tomorrow = Day(2026, 12, 24)
        let entries = [
            LedgerEntry(kind: .income, day: tomorrow, createdAt: Sample.at(9, day: 24), amount: Money(rupees: 1_000), accountID: Sample.bank),
            LedgerEntry(kind: .refund, day: tomorrow, createdAt: Sample.at(9, day: 24), amount: Money(rupees: 200), accountID: Sample.bank),
            Sample.transfer(5_000, from: Sample.bank, to: Sample.savings, fee: 10, day: tomorrow),
        ]
        let ledger = Sample.ledger(entries, [confirmed, Sample.confirmed(.account(Sample.savings), rupees: 0)])
        #expect(ledger.balance(of: Sample.bank, on: tomorrow) == Money(rupees: 36_190))
        #expect(ledger.balance(of: Sample.savings, on: tomorrow) == Money(rupees: 5_000))
    }
}
