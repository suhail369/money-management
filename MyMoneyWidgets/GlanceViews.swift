import MoneyCore
import SwiftUI
import WidgetKit

/// Around every widget: its background, where a tap leads, and what it says when it has no figures.
struct GlanceFrame<Content: View>: View {
    private let glance: Glance?
    private let link: GlanceLink
    private let content: (Glance) -> Content

    init(_ glance: Glance?, link: GlanceLink, @ViewBuilder content: @escaping (Glance) -> Content) { (self.glance, self.link, self.content) = (glance, link, content) }

    var body: some View {
        Group {
            if let glance { content(glance) } else { Prompt(symbol: "indianrupeesign", color: .accent, text: "Open MyMoney to see your figures") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // A widget can't scroll, so very large text wouldn't fit.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .containerBackground(Color.card, for: .widget)
        .widgetURL((glance == nil ? .home : link).url)
    }
}

struct InBankCard: View {
    let glance: Glance

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Tile(symbol: "building.columns.fill", color: .iconBlue)
            Spacer(minLength: 0)
            InBankFigure(glance: glance)
        }
    }
}

struct CardDuesCard: View {
    let glance: Glance

    var body: some View {
        if let dues = glance.cardDues {
            VStack(alignment: .leading, spacing: 4) {
                Tile(symbol: "creditcard.fill", color: .iconBlack)
                Spacer(minLength: 0)
                CardDuesFigure(dues: dues, notSet: glance.limitsNotSet)
            }
        } else {
            Prompt(symbol: "creditcard.fill", color: .iconBlack, text: "Add a credit card to see what you owe")
        }
    }
}

/// Card dues and the budget lead to their own pages. The rest leads to Home, like the widget as a whole.
struct OverviewCard: View {
    @Environment(\.widgetRenderingMode) private var mode
    let glance: Glance

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                InBankFigure(glance: glance)
                Spacer(minLength: 0)
                if let dues = glance.cardDues { Link(destination: GlanceLink.bills.url) { CardDuesFigure(dues: dues, notSet: glance.limitsNotSet) } }
            }
            Rectangle().fill(mode == .fullColor ? Color.cardBorder : .white.opacity(0.35)).frame(width: 1)
            Link(destination: GlanceLink.budget.url) { BudgetPart(report: glance.budget) }
        }
    }
}

/// What is left of the month's budget. Fills a small widget, or half of a wide one.
struct BudgetPart: View {
    @Environment(\.widgetRenderingMode) private var mode
    let report: BudgetReport?

    var body: some View {
        if let report {
            let isOver = report.left.isNegative, left = isOver ? -report.left : report.left
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Name("Budget")
                    Spacer(minLength: 0)
                    // Reaches into the margin, so that "Budget" stays level with "In bank" beside it.
                    LevelBadge(level: report.level).padding(.vertical, -4)
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 0) {
                    AmountText(amount: left, style: .number, showsPaise: left.paise % 100 != 0)
                    Name("\(isOver ? "over" : "left of") \(report.budget.formatted())")
                }
                Spacer(minLength: 0)
                TickBar(fraction: Double(report.percent) / 100, color: report.level.barColor, empty: mode == .fullColor ? .tick : .white.opacity(0.35), marker: report.elapsed)
            }
            .accessibilityElement(children: .combine)
        } else {
            Prompt(symbol: "chart.pie.fill", color: .iconGreen, text: "Set a monthly budget")
        }
    }
}

private struct InBankFigure: View {
    let glance: Glance

    var body: some View {
        let count = glance.accountsNotSet
        Figure(name: "In bank", amount: glance.inBank, note: count == 0 ? nil : "\(count) \(count == 1 ? "account" : "accounts") not set yet")
    }
}

private struct CardDuesFigure: View {
    let dues: Money
    let notSet: Int

    var body: some View {
        Figure(name: "Card dues", amount: dues, note: notSet == 0 ? nil : "\(notSet) \(notSet == 1 ? "limit" : "limits") not set yet")
    }
}

private struct Figure: View {
    let name: String
    let amount: Money
    /// What the amount leaves out.
    let note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Name(name)
            AmountText(amount: amount, style: .number, showsPaise: amount.paise % 100 != 0)
            if let note { Text(note).textStyle(.caption).foregroundStyle(Color.warning).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Stands where the figures go until there are any.
private struct Prompt: View {
    let symbol: String
    let color: Color
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Tile(symbol: symbol, color: color)
            Spacer(minLength: 0)
            Text(text).textStyle(.row).foregroundStyle(Color.textPrimary).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Tinted and clear Home Screens

// There iOS paints everything white and only keeps how see-through it is. White on a coloured shape would disappear.

private struct Name: View {
    @Environment(\.widgetRenderingMode) private var mode
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).textStyle(.label).foregroundStyle(mode == .fullColor ? Self.grey : .white.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.7)
    }

    /// Lighter than in the app when it is dark, because iOS makes the background of a dark widget lighter.
    private static let grey = Color(light: 0x767676, dark: 0xA0A0A0)
}

private struct Tile: View {
    @Environment(\.widgetRenderingMode) private var mode
    let symbol: String
    let color: Color

    var body: some View {
        if mode == .fullColor {
            IconTile(symbol: symbol, color: color)
        } else {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).frame(height: Metrics.iconTile).accessibilityHidden(true)
        }
    }
}

private struct LevelBadge: View {
    @Environment(\.widgetRenderingMode) private var mode
    let level: BudgetReport.Level

    var body: some View {
        if mode == .fullColor { Badge(text: level.title, tone: level.badge).fixedSize() } else { Text(level.title).textStyle(.caption).fontWeight(.semibold).fixedSize() }
    }
}
