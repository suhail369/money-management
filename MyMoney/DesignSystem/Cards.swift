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
                } else {
                    Text("Set limit").textStyle(.title).foregroundStyle(Color.accentText)
                }
            }
            if let line {
                TickBar(fraction: line.usedFraction, color: .accentText)
                Text("\(line.used.formatted()) used of \(line.limit.formatted())")
                    .textStyle(.caption).foregroundStyle(Color.textSecondary)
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
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var amounts: some View {
        let isOver = report.left.isNegative
        AmountText(amount: isOver ? -report.left : report.left, style: .number, showsPaise: false)
        Text("\(isOver ? "over" : "left of") \(report.budget.formatted())").textStyle(.label).foregroundStyle(Color.textSecondary)
    }

    private var spent: some View { Text("\(report.percent)% spent") }
    private var pace: some View { Text("\(report.safePerDay.formatted()) a day, \(report.daysLeft) days") }
}

extension CreditLine {
    var usedFraction: Double { Double(used.paise) / Double(max(1, limit.paise)) }
}

/// Cards in two columns, or one when text is very large.
struct CardGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: Content

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Metrics.cardGap), count: typeSize.isAccessibilitySize ? 1 : 2),
                  spacing: Metrics.cardGap) { content }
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
