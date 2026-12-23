import Foundation
import Testing
@testable import MoneyCore

@Suite struct ConfirmTests {
    let today = Sample.today

    @Test func eachTargetHasItsFigure() {
        let ledger = Sample.ledger([Sample.spend(500, from: Sample.cardA)], [
            Sample.confirmed(.account(Sample.bank), rupees: 10_000),
            Sample.confirmed(.account(Sample.soloCard), rupees: 70_000),
            Sample.confirmed(.limitGroup(Sample.shared), rupees: 150_000),
            Sample.confirmed(.cardOwed(Sample.cardA), rupees: 4_000),
        ])
        #expect(ledger.figure(for: .account(Sample.bank), on: today) == Money(rupees: 10_000))
        #expect(ledger.figure(for: .account(Sample.soloCard), on: today) == Money(rupees: 70_000))
        #expect(ledger.figure(for: .limitGroup(Sample.shared), on: today) == Money(rupees: 149_500))
        #expect(ledger.figure(for: .cardOwed(Sample.cardA), on: today) == Money(rupees: 4_500))
        #expect(ledger.figure(for: .account(Sample.savings), on: today) == nil)
    }

    @Test func oldAvailableLimitIsNeverReadAsMoneyOwed() {
        let ledger = Sample.ledger([], [Sample.confirmed(.account(Sample.cardA), rupees: 70_000)])
        #expect(ledger.amountOwed(onGroupedCard: Sample.cardA, on: today) == nil)
    }

    @Test func aZeroLimitIsNotSet() {
        let card = Account(name: "New Card", group: .creditCard)
        let ledger = Ledger(accounts: [card], checkpoints: [Sample.confirmed(.account(card.id), rupees: 5_000)])
        #expect(ledger.creditLine(.account(card.id), on: today) == nil)
        #expect(ledger.homeTotals(on: today).unconfirmedLines == [.account(card.id)])
    }

    @Test func previewsAnEntryWithoutChangingTheLedger() {
        let ledger = Sample.ledger([], [Sample.confirmed(.account(Sample.bank), rupees: 10_000)])
        let after = ledger.adding(Sample.spend(640))
        #expect(after.balance(of: Sample.bank, on: today) == Money(rupees: 9_360))
        #expect(ledger.balance(of: Sample.bank, on: today) == Money(rupees: 10_000))
    }

    @Test func listsRecentEntriesToTickOff() {
        let old = Sample.spend(1, day: Day(2026, 12, 10)), recent = Sample.spend(2, day: Day(2026, 12, 20))
        let later = Sample.spend(3), future = Sample.spend(4, day: Day(2026, 12, 25)), elsewhere = Sample.spend(5, from: Sample.savings)
        let incoming = Sample.transfer(6, from: Sample.savings, to: Sample.bank, day: Day(2026, 12, 22))
        let checkpoint = Sample.confirmed(.account(Sample.bank), rupees: 10_000, day: 18)
        var stuck = Sample.spend(7, day: Day(2026, 12, 11), created: Sample.at(21, day: 11))
        stuck.fromChoice = InclusionChoice(checkpointID: checkpoint.id, isIncluded: false)

        let items = Sample.ledger([old, recent, later, future, elsewhere, incoming, stuck], [checkpoint])
            .reviewItems(for: .account(Sample.bank), on: today)
        #expect(items.map(\.entry.amount) == [3, 6, 2, 7].map { Money(rupees: $0) })
        #expect(items.map(\.side) == [.from, .to, .from, .from])
        #expect(items.map(\.wasPending) == [false, false, false, true])
        #expect(items.map(\.effect) == [-3, 6, -2, -7].map { Money(rupees: $0) })
    }

    @Test func sharedLimitListsEveryCard() {
        let items = Sample.ledger([Sample.spend(1, from: Sample.cardA), Sample.spend(2, from: Sample.cardB), Sample.spend(3, from: Sample.soloCard)])
            .reviewItems(for: .limitGroup(Sample.shared), on: today)
        #expect(Set(items.map(\.entry.amount)) == [Money(rupees: 1), Money(rupees: 2)])
    }

    @Test(arguments: [
        ("1200", "1,200", 120_000), ("1,00,000", "1,00,000", 10_000_000), ("12.", "12.", 1_200), ("12.5", "12.5", 1_250),
        ("12.345", "12.34", 1_234), ("0012", "12", 1_200), (".5", "0.5", 50), ("₹ 45a0", "450", 45_000), ("1.2.3", "1.23", 123),
        ("12345678901", "12,34,56,789", 12_345_678_900), ("0", "0", 0),
    ] as [(String, String, Int64)])
    func cleansTypedAmounts(raw: String, text: String, paise: Int64) {
        let input = AmountInput(raw)
        #expect(input.text == text)
        #expect(input.money == Money(paise: paise))
    }

    /// Old text, where the change starts and ends, what was typed, new text, new cursor.
    @Test(arguments: [
        ("8,000", 5, 5, "0", "80,000", 6), ("", 0, 0, "5", "5", 1),
        ("1,20,000", 1, 1, "5", "15,20,000", 3), ("1,20,000", 8, 8, ".", "1,20,000.", 9),
        // Deleting a comma deletes the digit before it, or the key would seem broken.
        ("1,20,000", 4, 5, "", "12,000", 3), ("1,20,000", 7, 8, "", "12,000", 6),
        ("1,20,000", 0, 8, "4500.5", "4,500.5", 7), ("12", 0, 2, "", "", 0), ("12.34", 5, 5, "5", "12.34", 5),
        ("1,200", 5, 5, "a", "1,200", 5),
    ] as [(String, Int, Int, String, String, Int)])
    func editsKeepEveryDigitAndTheCursor(old: String, from: Int, to: Int, typed: String, new: String, cursor: Int) {
        let result = AmountInput.edit(old, replacing: from..<to, with: typed)
        #expect(result.input.text == new)
        #expect(result.cursor == cursor)
    }

    @Test func ratesKeepMoreDecimals() {
        #expect(AmountInput("0.0033219", decimals: 6).value == Decimal(string: "0.003321"))
        #expect(AmountInput(Decimal(string: "0.0033")!, decimals: 6).text == "0.0033")
        #expect(AmountInput(Decimal(string: "1234.5")!).text == "1,234.50")
        #expect(AmountInput.edit("88.43", replacing: 5..<5, with: "7", decimals: 6).input.value == Decimal(string: "88.437"))
        #expect(AmountInput("12.345").money == Money(paise: 1_234))
    }

    @Test func typingAnyNumberOneKeyAtATimeLosesNothing() {
        for number in [80_000, 120_000, 1_234_567, 999_999_999] as [Int64] {
            var text = ""
            for key in String(number) { text = AmountInput.edit(text, replacing: text.count..<text.count, with: String(key)).input.text }
            #expect(AmountInput(text).money == Money(rupees: number))
        }
    }

    @Test func emptyAmountIsUnknownNotZero() {
        #expect(AmountInput("").money == nil)
        #expect(AmountInput("abc").text == "")
        #expect(AmountInput(Money(rupees: 1_20_000)).text == "1,20,000")
        #expect(AmountInput(Money(rupees: 5, paise: 5)).text == "5.05")
    }
}
