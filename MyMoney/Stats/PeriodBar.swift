import MoneyCore
import MoneyStorage
import SwiftUI

/// The chosen period between two arrows, as far as there are entries.
struct PeriodBar: View {
    @Environment(MoneyStore.self) private var store
    @Binding var period: Period

    var body: some View {
        let days = store.ledger.activityDays(today: store.today)
        StepBar(title: period.title, unit: period.unit.title.lowercased(), hasEarlier: period.firstDay > days.lowerBound, hasLater: period.lastDay < days.upperBound) {
            period = period.adding($0)
        }
    }
}

/// The first and the last day of a period the user makes up.
struct DatesPicker: View {
    let first: Day
    let last: Day
    let onPick: (Period) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { from; Spacer(minLength: 0); to }
            VStack(alignment: .leading, spacing: 8) { from; to }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textStyle(.label)
        .foregroundStyle(Color.textSecondary)
    }

    // The other day moves along when they would be the wrong way round.
    private var from: some View { field("From", first) { .dates($0, max($0, last)) } }
    private var to: some View { field("To", last) { .dates(min($0, first), $0) } }

    private func field(_ title: String, _ day: Day, _ period: @escaping (Day) -> Period) -> some View {
        HStack(spacing: 6) {
            Text(title).accessibilityHidden(true)
            DatePicker(title, selection: Binding { day.date() } set: { onPick(period(Day($0))) }, displayedComponents: .date).labelsHidden()
        }
        .fixedSize()
    }
}

/// Twelve weeks or months, or the years with entries, next to each other. Nothing for chosen dates.
struct PeriodColumns: View {
    @Environment(MoneyStore.self) private var store
    @Binding var period: Period
    let total: (Period) -> Money

    var body: some View {
        let columns = period.columns(today: store.today, since: store.ledger.activityDays(today: store.today).lowerBound)
        if columns.count > 1 {
            TitledSection(title: "Each \(period.unit.title.lowercased())") {
                ColumnChart(columns: columns.map(column), chosen: period) { period = $0 }
            }
        }
    }

    private func column(_ period: Period) -> ColumnChart<Period>.Column {
        let amount = total(period), date = period.firstDay.date()
        let (label, group) = switch period.unit {
        case .week, .dates: ("\(period.firstDay.day)", date.formatted(.dateTime.month(.abbreviated)))
        case .month: (date.formatted(.dateTime.month(.narrow)), "\(period.firstDay.year)")
        case .year: ("\(period.firstDay.year)", "")
        }
        return .init(id: period, height: Double(max(amount, .zero).paise), label: label, group: group, spoken: "\(period.title), \(amount.formatted())")
    }
}

extension Period.Unit {
    var title: String {
        switch self {
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        case .dates: "Dates"
        }
    }
}

extension Period {
    /// Such as `21 – 27 Dec 2026`, `December 2026` or `2026`.
    var title: String {
        switch self {
        case .week, .dates: (firstDay...lastDay).title(showsYear: true)
        case .month(let month): month.title
        case .year(let year): "\(year)"
        }
    }
}
