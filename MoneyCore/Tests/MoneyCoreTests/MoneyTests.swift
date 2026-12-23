import Testing
@testable import MoneyCore

@Suite struct MoneyTests {
    @Test(arguments: [
        (0, "₹0"), (99_900, "₹999"), (100_000, "₹1,000"), (12_000_000, "₹1,20,000"),
        (100_000_000 * 10, "₹1,00,00,000"), (123_456_789, "₹12,34,567.89"),
        (-432_150, "-₹4,321.50"), (5, "₹0.05"),
    ] as [(Int64, String)])
    func formatsTheIndianWay(paise: Int64, expected: String) {
        #expect(Money(paise: paise).formatted() == expected)
    }

    @Test func showsPaiseWhenAsked() {
        #expect(Money(rupees: 40_000).formatted(alwaysShowPaise: true) == "₹40,000.00")
    }

    @Test func splitsIntoParts() {
        let parts = Money(paise: -12_000_050).parts
        #expect(parts.isNegative)
        #expect(parts.whole == "1,20,000")
        #expect(parts.fraction == "50")
    }

    @Test func addsWithoutDrift() {
        let tenPaise = Array(repeating: Money(paise: 10), count: 1_000)
        #expect(tenPaise.sum() == Money(rupees: 100))
        #expect(Money(rupees: 5, paise: 25) - Money(rupees: 6) == Money(paise: -75))
        #expect(Money(rupees: 2) * 3 == Money(rupees: 6))
    }
}

@Suite struct DayTests {
    @Test func monthEndClampsAndReturns() {
        let start = Day(2027, 1, 31)
        #expect(start.adding(months: 1) == Day(2027, 2, 28))
        #expect(start.adding(months: 2) == Day(2027, 3, 31))
        #expect(start.adding(months: 13) == Day(2028, 2, 29))
        #expect(Day(2027, 1, 15).adding(months: -1) == Day(2026, 12, 15))
    }

    @Test func monthLengths() {
        #expect(Month(2028, 2).dayCount == 29)
        #expect(Month(2100, 2).dayCount == 28)
        #expect(Month(2026, 12).dayCount == 31)
        #expect(Month(2026, 12).next == Month(2027, 1))
    }

    @Test func dayArithmeticCrossesYears() {
        #expect(Day(2026, 12, 31).adding(days: 1) == Day(2027, 1, 1))
        #expect(Day(2028, 3, 1).adding(days: -1) == Day(2028, 2, 29))
        #expect(Day(2026, 12, 23).days(until: Day(2027, 1, 2)) == 10)
        #expect(Day(2026, 12, 23) < Day(2027, 1, 1))
    }
}

@Suite struct DayDateTests {
    @Test func knowsWeekdaysAndDates() {
        #expect(Day(2026, 12, 23).weekday == 3)
        #expect(Day(2026, 12, 27).weekday == 7)
        #expect(Day(1969, 12, 31).weekday == 3)
        #expect(Day(Day(2026, 12, 23).date()) == Day(2026, 12, 23))
    }

    @Test func wholeRupeesAreRoundedForNarrowPlaces() {
        #expect(Money(paise: 576_666).wholeRupees == "5,767")
        #expect(Money(paise: 12_050).wholeRupees == "121")
        #expect(Money(paise: 12_049).wholeRupees == "120")
        #expect(Money(rupees: 130_010).wholeRupees == "1,30,010")
        #expect(Money(paise: -20_050).wholeRupees == "-201")
        #expect(Money(paise: -40).wholeRupees == "0")
    }
}
