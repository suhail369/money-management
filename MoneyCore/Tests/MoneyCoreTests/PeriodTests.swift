import Testing
@testable import MoneyCore

@Suite struct PeriodTests {
    let today = Sample.today

    @Test func weeksRunFromMondayToSundayAcrossMonthsAndYears() {
        let week = Period(.week, around: Day(2026, 12, 31))
        #expect(week.firstDay == Day(2026, 12, 28))
        #expect(week.lastDay == Day(2027, 1, 3))
        #expect(Period(.week, around: Day(2026, 12, 28)) == week)
        #expect(Period(.week, around: Day(2027, 1, 3)) == week)
        #expect(week.adding(-1).lastDay == Day(2026, 12, 27))
        #expect(week.contains(Day(2027, 1, 3)) && !week.contains(Day(2027, 1, 4)))
    }

    @Test func monthsAndYearsStepOverTheirEnds() {
        #expect(Period(.month, around: today).adding(1) == .month(Month(2027, 1)))
        #expect(Period.month(Month(2028, 2)).lastDay == Day(2028, 2, 29))
        #expect(Period(.year, around: today).adding(-1) == .year(2025))
        #expect(Period.year(2026).firstDay == Day(2026, 1, 1))
        #expect(Period.year(2026).lastDay == Day(2026, 12, 31))
    }

    @Test func chosenDatesStepByTheirOwnLength() {
        let days = Period.dates(Day(2026, 12, 21), Day(2026, 12, 30))
        #expect(days.adding(-1) == .dates(Day(2026, 12, 11), Day(2026, 12, 20)))
        #expect(days.adding(1) == .dates(Day(2026, 12, 31), Day(2027, 1, 9)))
    }

    @Test func changingTheLengthStaysOnTodayOrElseOnTheStart() {
        #expect(Period.year(2026).changed(to: .month, today: today) == .month(Month(2026, 12)))
        #expect(Period.year(2025).changed(to: .month, today: today) == .month(Month(2025, 1)))
        #expect(Period.month(Month(2026, 11)).changed(to: .week, today: today).firstDay == Day(2026, 10, 26))
        #expect(Period.month(Month(2026, 11)).changed(to: .dates, today: today) == .dates(Day(2026, 11, 1), Day(2026, 11, 30)))
        #expect(Period.dates(Day(2026, 3, 4), Day(2026, 5, 6)).changed(to: .year, today: today) == .year(2026))
    }

    @Test func columnsStayInPlaceWhileChoosingAmongThem() {
        let year = (1...12).map { Period.month(Month(2026, $0)) }
        #expect(Period.month(Month(2026, 12)).columns(today: today, since: nil) == year)
        #expect(Period.month(Month(2026, 1)).columns(today: today, since: nil) == year)
        #expect(Period.month(Month(2025, 12)).columns(today: today, since: nil).last == .month(Month(2025, 12)))
        #expect(Period.month(Month(2025, 3)).columns(today: today, since: nil).first == .month(Month(2025, 1)))
        #expect(Period.month(Month(2027, 1)).columns(today: today, since: nil).contains(.month(Month(2027, 1))))
        let weeks = Period(.week, around: today).columns(today: today, since: nil)
        #expect(weeks.count == 12)
        #expect(weeks.last?.firstDay == Day(2026, 12, 21))
        #expect(weeks.first?.firstDay == Day(2026, 10, 5))
    }

    @Test func yearColumnsBeginWithTheFirstEntry() {
        #expect(Period.year(2026).columns(today: today, since: Day(2024, 5, 1)) == [.year(2024), .year(2025), .year(2026)])
        #expect(Period.year(2026).columns(today: today, since: nil) == [.year(2026)])
        #expect(Period.dates(today, today).columns(today: today, since: nil).isEmpty)
    }

    @Test func aMonthsWeeksCoverEachOfItsDaysOnce() {
        #expect(Month(2026, 12).weeks == [Day(2026, 12, 1)...Day(2026, 12, 6), Day(2026, 12, 7)...Day(2026, 12, 13), Day(2026, 12, 14)...Day(2026, 12, 20),
                                          Day(2026, 12, 21)...Day(2026, 12, 27), Day(2026, 12, 28)...Day(2026, 12, 31)])
        // Starts on a Monday and has 28 days.
        #expect(Month(2027, 2).weeks.count == 4)
        // Starts on a Sunday.
        #expect(Month(2026, 11).weeks.first == Day(2026, 11, 1)...Day(2026, 11, 1))
    }

    @Test func aCalendarHasWholeWeeks() {
        let days = Month(2026, 12).calendarDays
        #expect(days.first == Day(2026, 11, 30))
        #expect(days.last == Day(2027, 1, 3))
        #expect(days.count == 35)
        #expect(Month(2027, 2).calendarDays.count == 28)
    }
}
