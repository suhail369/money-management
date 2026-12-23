/// A stretch of days to look back at.
public enum Period: Hashable, Sendable {
    public enum Unit: CaseIterable, Sendable { case week, month, year, dates }

    /// Begins on this Monday.
    case week(Day)
    case month(Month)
    case year(Int)
    /// The first and the last day.
    case dates(Day, Day)

    /// The one with this day in it. For `dates` that is its month, as a start to choose from.
    public init(_ unit: Unit, around day: Day) {
        self = switch unit {
        case .week: .week(day.monday)
        case .month: .month(day.inMonth)
        case .year: .year(day.year)
        case .dates: .dates(day.inMonth.firstDay, day.inMonth.lastDay)
        }
    }

    public var unit: Unit {
        switch self {
        case .week: .week
        case .month: .month
        case .year: .year
        case .dates: .dates
        }
    }

    public var firstDay: Day {
        switch self {
        case .week(let monday): monday
        case .month(let month): month.firstDay
        case .year(let year): Day(year, 1, 1)
        case .dates(let first, _): first
        }
    }

    public var lastDay: Day {
        switch self {
        case .week(let monday): monday.adding(days: 6)
        case .month(let month): month.lastDay
        case .year(let year): Day(year, 12, 31)
        case .dates(_, let last): last
        }
    }

    public func contains(_ day: Day) -> Bool { firstDay <= day && day <= lastDay }

    /// Later, or earlier with a minus. Chosen dates move by their own length.
    public func adding(_ steps: Int) -> Period {
        switch self {
        case .week(let monday): return .week(monday.adding(days: 7 * steps))
        case .month(let month): return .month(month.adding(steps))
        case .year(let year): return .year(year + steps)
        case .dates(let first, let last):
            let length = (first.days(until: last) + 1) * steps
            return .dates(first.adding(days: length), last.adding(days: length))
        }
    }

    /// Another length at the same place: on today when that is in here, or else at the start.
    public func changed(to unit: Unit, today: Day) -> Period {
        unit == .dates ? .dates(firstDay, lastDay) : Period(unit, around: contains(today) ? today : firstDay)
    }

    /// Twelve of these next to each other with this one among them, the last being the one with today in it.
    /// Earlier ones come twelve at a time, so columns stay where they are while the user chooses among them.
    /// Years begin with the one that has the first entry. Chosen dates have no columns.
    public func columns(today: Day, since firstEntry: Day?) -> [Period] {
        guard unit != .dates else { return [] }
        let current = Period(unit, around: today), back = steps(to: current)
        let page = back >= 0 ? back / 12 : -((11 - back) / 12)
        let all = (0..<12).map { current.adding($0 - 11 - 12 * page) }
        guard unit == .year else { return all }
        let start = min(firstEntry ?? today, today, firstDay)
        return all.filter { $0.lastDay >= start }
    }

    private func steps(to other: Period) -> Int {
        let (a, b) = (firstDay, other.firstDay)
        return switch unit {
        case .week: a.days(until: b) / 7
        case .month: (b.year - a.year) * 12 + b.month - a.month
        case .year: b.year - a.year
        case .dates: 0
        }
    }
}

extension Day {
    /// The Monday of its week.
    var monday: Day { adding(days: 1 - weekday) }
}

extension Month {
    /// Monday to Sunday, cut off where the month begins and ends, so the weeks add up to the month.
    public var weeks: [ClosedRange<Day>] {
        var result: [ClosedRange<Day>] = [], start = firstDay
        while start <= lastDay {
            result.append(start...min(start.monday.adding(days: 6), lastDay))
            start = start.monday.adding(days: 7)
        }
        return result
    }

    /// Whole weeks from Monday, with the days before and after the month that fill them up.
    public var calendarDays: [Day] {
        let first = firstDay.monday
        return (0..<first.days(until: lastDay.monday) + 7).map { first.adding(days: $0) }
    }
}
