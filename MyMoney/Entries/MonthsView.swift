import MoneyCore
import MoneyStorage
import SwiftUI

/// The months of a year. Tapping one shows its weeks, and tapping a week goes to its days.
struct MonthsView: View {
    @Environment(MoneyStore.self) private var store
    let months: [MonthLine]
    @Binding var opened: Set<Month>
    let onPick: (Month, ClosedRange<Day>) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Color.track.frame(height: 8)
            ForEach(months) { line in
                let isOpen = opened.contains(line.month)
                Button {
                    withAnimation(.snappy(duration: 0.25)) { opened.formSymmetricDifference([line.month]) }
                } label: {
                    PeriodRow(title: line.month.name, received: line.received, spent: line.spent, isOpen: isOpen)
                }
                .buttonStyle(.plain)
                .accessibilityHint(isOpen ? "Hides the weeks" : "Shows the weeks")
                if isOpen {
                    ForEach(line.weeks) { week in
                        Button { onPick(line.month, week.days) } label: {
                            PeriodRow(title: week.days.title(), received: week.received, spent: week.spent, isCurrent: week.days.contains(store.today))
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows the days")
                    }
                }
                Color.cardBorder.frame(height: 1)
            }
        }
    }
}

/// A month, or a week inside it when `isOpen` is nil.
private struct PeriodRow: View {
    @ScaledMetric(relativeTo: .subheadline) private var amountWidth: CGFloat = 102
    let title: String
    let received: Money
    let spent: Money
    var isOpen: Bool?
    var isCurrent = false

    private var isWeek: Bool { isOpen == nil }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                name.fixedSize()
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    amounts.frame(minWidth: amountWidth, alignment: .trailing)
                }
            }
            VStack(alignment: .leading, spacing: 4) { name; HStack(spacing: 18) { amounts } }
            VStack(alignment: .leading, spacing: 4) { name; amounts }
        }
        .frame(maxWidth: .infinity, minHeight: isWeek ? 44 : 54, alignment: .leading)
        .padding(.leading, isWeek ? 22 : 0)
        .padding(.horizontal, EntriesView.margin)
        .padding(.vertical, 2)
        .background(isWeek ? Color.track.opacity(0.6) : .clear)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), income \(received.formatted()), spent \(spent.formatted())")
    }

    private var name: some View {
        HStack(spacing: 8) {
            if let isOpen {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.textSecondary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 14)
            }
            Text(title).textStyle(isWeek ? .label : .row).fontWeight(isWeek && !isCurrent ? .regular : .semibold)
                .foregroundStyle(isCurrent ? Color.accentText : isWeek ? .textSecondary : .textPrimary)
        }
    }

    @ViewBuilder private var amounts: some View {
        Text(received.formatted()).textStyle(isWeek ? .label : .row).foregroundStyle(received == .zero ? Color.textSecondary : .income).fixedSize()
        Text(spent.formatted()).textStyle(isWeek ? .label : .row).fontWeight(isWeek ? .regular : .semibold).foregroundStyle(Color.textPrimary).fixedSize()
    }
}

extension ClosedRange<Day> {
    /// Such as `21 – 27 Dec`.
    func title(showsYear: Bool = false) -> String {
        guard lowerBound < upperBound else {
            let day = Date.FormatStyle.dateTime.day().month(.abbreviated)
            return lowerBound.date().formatted(showsYear ? day.year() : day)
        }
        let days = Date.IntervalFormatStyle.interval.day().month(.abbreviated)
        return (lowerBound.date()..<upperBound.date()).formatted(showsYear ? days.year() : days)
    }
}
