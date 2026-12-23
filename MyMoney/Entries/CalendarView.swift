import MoneyCore
import MoneyStorage
import SwiftUI

/// One month in weeks, with what came in and went out each day. The chosen day's entries are listed below.
struct CalendarView: View {
    @Environment(MoneyStore.self) private var store
    let month: Month
    let days: [DayEntries]
    let chosen: Day?
    let onChoose: (Day) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        let groups = Dictionary(uniqueKeysWithValues: days.map { ($0.day, $0) })
        VStack(alignment: .leading, spacing: 0) {
            Color.track.frame(height: 8)
            weekdays.padding(.horizontal, 8).padding(.vertical, 6)
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(month.calendarDays, id: \.self) { day in
                    if day.inMonth == month {
                        Button { onChoose(day) } label: { CalendarCell(day: day, group: groups[day], isToday: day == store.today, isChosen: day == chosen) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(label(day, groups[day]))
                            .accessibilityAddTraits(day == chosen ? .isSelected : [])
                    } else {
                        CalendarCell(day: day, group: nil, isToday: false, isChosen: false).opacity(0.35).accessibilityHidden(true)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            Color.track.frame(height: 8)
            details(groups)
        }
    }

    private var weekdays: some View {
        HStack(spacing: 0) {
            // Read from the first week, so the names follow the iPhone's language.
            ForEach(month.calendarDays.prefix(7), id: \.self) { day in
                Text(day.date().formatted(.dateTime.weekday(.abbreviated)))
                    .textStyle(.caption).foregroundStyle(day.weekday < 6 ? Color.textSecondary : day.weekdayColor)
                    .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func details(_ groups: [Day: DayEntries]) -> some View {
        if let chosen, let group = groups[chosen] {
            DaySection(group: group)
        } else {
            Text(chosen.map(emptyText) ?? "Tap a day to see its entries")
                .textStyle(.body).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity).padding(.horizontal, Metrics.margin).padding(.vertical, 28)
        }
    }

    private func emptyText(_ day: Day) -> String {
        day == store.today ? "Nothing today" : "Nothing on \(day.date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))"
    }

    private func label(_ day: Day, _ group: DayEntries?) -> String {
        let name = day.date().formatted(.dateTime.weekday(.wide).day().month(.wide))
        guard let group else { return "\(name), nothing" }
        return "\(name), income \(group.received.formatted()), spent \(group.spent.formatted())"
    }
}

private struct CalendarCell: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let day: Day
    let group: DayEntries?
    let isToday: Bool
    let isChosen: Bool

    var body: some View {
        VStack(spacing: 2) {
            Text("\(day.day)").textStyle(.label).fontWeight(isToday ? .semibold : .medium)
                .foregroundStyle(isToday ? Color.onAccent : day.weekdayColor)
                .frame(minWidth: 26, minHeight: 22)
                .background { if isToday { Capsule().fill(Color.accent) } }
            if let group {
                if typeSize.isAccessibilitySize {
                    // Seven amounts in a row can't be large. The list below has them.
                    Circle().fill(Color.accentText).frame(width: 7, height: 7)
                } else if group.received == .zero && group.spent == .zero {
                    // Only transfers, or entries of family accounts.
                    Circle().fill(Color.textLargeMuted).frame(width: 5, height: 5).padding(.top, 3)
                } else {
                    if group.received != .zero { amount(group.received, .income) }
                    if group.spent != .zero { amount(group.spent, .textPrimary) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 5)
        .frame(maxWidth: .infinity, minHeight: 60)
        .background { if isChosen { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.track) } }
        .overlay(alignment: .top) { Color.cardBorder.frame(height: isChosen ? 0 : 1) }
        .contentShape(Rectangle())
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func amount(_ amount: Money, _ color: Color) -> some View {
        Text(amount.wholeRupees).font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 1)
    }
}

extension Day {
    /// Saturday and Sunday stand out, so weeks are easy to see.
    var weekdayColor: Color {
        switch weekday {
        case 6: .saturday
        case 7: .danger
        default: .textPrimary
        }
    }

    var weekdayBackground: Color {
        switch weekday {
        case 6: .saturdayBackground
        case 7: .dangerBackground
        default: .track
        }
    }
}
