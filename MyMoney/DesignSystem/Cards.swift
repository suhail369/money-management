import MoneyCore
import SwiftUI

struct AccountCard: View {
    let name: String
    let symbol: String
    let color: Color
    /// Nil when the balance was never confirmed.
    let balance: Money?
    var footnote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            IconTile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).textStyle(.label).foregroundStyle(Color.textSecondary).lineLimit(1)
                if let balance {
                    Text(balance.formatted()).textStyle(.title).foregroundStyle(Color.textPrimary)
                        .lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
                } else {
                    Text("Set balance").textStyle(.title).foregroundStyle(Color.accentText)
                }
                if let footnote { Text(footnote).textStyle(.caption).foregroundStyle(Color.textSecondary).padding(.top, 4) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(dashed: balance == nil)
        .accessibilityElement(children: .combine)
    }
}

struct CreditCardCard: View {
    let name: String
    /// Nil when the available limit was never confirmed.
    let line: CreditLine?
    var footnote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            IconTile(symbol: "creditcard.fill", color: .iconBlack)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).textStyle(.label).foregroundStyle(Color.textSecondary).lineLimit(1)
                if let line {
                    Text("\(line.left.formatted()) \(Text("left").foregroundStyle(Color.textSecondary))")
                        .textStyle(.title).foregroundStyle(Color.textPrimary).lineLimit(1).minimumScaleFactor(0.6)
                        // Only a narrow card makes it smaller. Without this, the tallest one in a row does too.
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Set limit").textStyle(.title).foregroundStyle(Color.accentText)
                }
            }
            if let line {
                TickBar(fraction: line.usedFraction, color: .accentText)
                VStack(alignment: .leading, spacing: 2) {
                    if let percent = line.percentUsed { Text("\(percent) used").textStyle(.label).fontWeight(.medium).foregroundStyle(Color.textPrimary) }
                    Text("\(line.used.formatted()) of \(line.limit.formatted())").textStyle(.caption).foregroundStyle(Color.textSecondary)
                }
            }
            if let footnote { Text(footnote).textStyle(.caption).foregroundStyle(Color.textSecondary) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(dashed: line == nil)
        .accessibilityElement(children: .combine)
    }
}

struct BudgetCard: View {
    let title: String
    let report: BudgetReport
    /// Something else that needs attention, such as a category that is nearly used up.
    var warning: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
                Spacer()
                Badge(text: report.level.title, tone: report.level.badge)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) { amounts }
                VStack(alignment: .leading, spacing: 2) { amounts }
            }
            TickBar(fraction: Double(report.percent) / 100, color: report.level.barColor,
                    marker: report.elapsed)
            ViewThatFits(in: .horizontal) {
                HStack { spent; Spacer(); pace }
                VStack(alignment: .leading, spacing: 2) { spent; pace }
            }
            .textStyle(.label)
            .foregroundStyle(Color.textSecondary)
            if report.stillDue > .zero {
                Text("Keeps \(report.stillDue.formatted()) for what is due later this month").textStyle(.label).foregroundStyle(Color.textSecondary)
            }
            if let warning { Text(warning).textStyle(.label).foregroundStyle(Color.danger) }
        }
        .card()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var amounts: some View {
        let isOver = report.left.isNegative
        AmountText(amount: isOver ? -report.left : report.left, style: .number, showsPaise: report.left.paise % 100 != 0)
        Text("\(isOver ? "over" : "left of") \(report.budget.formatted())").textStyle(.label).foregroundStyle(Color.textSecondary)
    }

    private var spent: some View { Text("\(report.percent)% spent") }

    private var pace: some View {
        let days = report.daysLeft == 1 ? "1 day" : "\(report.daysLeft) days"
        // Whole rupees, rounded down, so it never promises more than there is.
        let perDay = Money(rupees: report.safePerDay.paise / 100)
        return Text(report.daysLeft == 0 ? "Last day" : perDay > .zero ? "\(perDay.formatted()) a day for \(days)" : "\(days) to go")
    }
}

extension CreditLine {
    var usedFraction: Double { Double(used.paise) / Double(max(1, limit.paise)) }
}

/// Cards in two columns, or one when text is very large.
struct CardGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: Content

    var body: some View {
        CardColumns(count: typeSize.isAccessibilitySize ? 1 : 2, gap: Metrics.cardGap) { content }
    }
}

/// Equal columns, with each row as tall as its tallest card. Unlike a lazy grid it always knows where every card is, so they can be dragged.
private struct CardColumns: Layout {
    let count: Int
    let gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width, rows = rowHeights(subviews, in: width)
        return CGSize(width: width, height: rows.reduce(0, +) + gap * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = columnWidth(in: bounds.width), rows = rowHeights(subviews, in: bounds.width)
        var y = bounds.minY
        for (row, height) in rows.enumerated() {
            for index in (row * count)..<min((row + 1) * count, subviews.count) {
                subviews[index].place(at: CGPoint(x: bounds.minX + CGFloat(index % count) * (column + gap), y: y), proposal: ProposedViewSize(width: column, height: height))
            }
            y += height + gap
        }
    }

    private func columnWidth(in width: CGFloat) -> CGFloat { max(0, (width - gap * CGFloat(count - 1)) / CGFloat(count)) }

    private func rowHeights(_ subviews: Subviews, in width: CGFloat) -> [CGFloat] {
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: columnWidth(in: width), height: nil)).height }
        return stride(from: 0, to: heights.count, by: count).map { heights[$0..<min($0 + count, heights.count)].max() ?? 0 }
    }
}

struct TitledSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
            content
        }
    }
}

/// The text above a list. As a header, because the round corners of a row would cut into it.
struct ListIntro: View {
    let text: String

    var body: some View {
        Section {} header: {
            Text(text).textStyle(.body).foregroundStyle(Color.textSecondary).textCase(nil)
        }
    }
}

/// Tappable row with a round icon, used in floating sheets.
struct ChoiceRow: View {
    let title: String
    let detail: String
    let symbol: String
    let color: Color
    var isSelected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconTile(symbol: symbol, color: color, shape: .round)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
                    Text(detail).textStyle(.label).foregroundStyle(Color.textSecondary)
                }
                Spacer(minLength: 0)
                if isSelected { Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.accentText).accessibilityHidden(true) }
            }
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
