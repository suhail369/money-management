import MoneyCore
import MoneyStorage
import SwiftUI

/// Text on paper. Its size never follows the iPhone's text size, so a report looks the same for everybody.
enum ReportText {
    case title, heading, figure, row, strong, body, small, tiny

    /// Also used to measure, so a line gets the space it needs.
    var font: UIFont {
        let (size, weight): (CGFloat, UIFont.Weight) = switch self {
        case .title: (25, .bold)
        case .heading: (14, .semibold)
        case .figure: (17, .semibold)
        case .row: (10, .medium)
        case .strong: (10, .semibold)
        case .body: (10, .regular)
        case .small: (8.5, .regular)
        case .tiny: (7, .regular)
        }
        return .monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    /// Longer text is cut off, so one entry never fills more than a page.
    static let mostLines = 40

    func height(of text: String, width: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let font = font, options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        // A little narrower than it is drawn, because the two don't always break a line at the same letter.
        let size = (text as NSString).boundingRect(with: CGSize(width: width - 2, height: .greatestFiniteMagnitude), options: options, attributes: [.font: font], context: nil)
        return min(ceil(size.height), ceil(font.lineHeight * CGFloat(Self.mostLines))) + 1
    }
}

extension View {
    func reportText(_ style: ReportText, _ color: Color = .textPrimary) -> some View {
        font(Font(style.font as CTFont)).foregroundStyle(color)
    }
}

/// One line of a report, or a drawing that is never split.
@MainActor
struct ReportBlock {
    let height: CGFloat
    let view: () -> AnyView

    init(_ height: CGFloat, @ViewBuilder _ view: @escaping () -> some View) {
        self.height = height
        self.view = { AnyView(view()) }
    }
}

// MARK: Summary

/// Spent, income and what is left of it, side by side.
struct ReportFigures: View {
    let figures: [(title: String, amount: Money, color: Color)]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(figures, id: \.title) { figure in
                VStack(alignment: .leading, spacing: 4) {
                    Text(figure.title).reportText(.small, .textSecondary)
                    Text(figure.amount.formatted()).reportText(.figure, figure.color).lineLimit(1).minimumScaleFactor(0.5)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .frame(height: 52)
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.cardBorder) }
            }
        }
    }
}

/// The app's ruler, drawn as shapes so it stays sharp on paper.
struct ReportTicks: Shape {
    var from = 0.0
    let to: Double

    func path(in rect: CGRect) -> Path {
        let count = 104, step = (rect.width - 2) / CGFloat(count - 1)
        var path = Path()
        for index in Int((from * Double(count)).rounded())..<max(Int((min(max(to, from), 1) * Double(count)).rounded()), Int((from * Double(count)).rounded())) {
            path.addRoundedRect(in: CGRect(x: CGFloat(index) * step, y: rect.minY, width: 2, height: rect.height), cornerSize: CGSize(width: 1, height: 1))
        }
        return path
    }
}

struct ReportBudget: View {
    let budget: Money
    let spent: Money
    let percent: Int

    var body: some View {
        let left = budget - spent, isOver = left < .zero, used = min(Double(percent) / 100, 1)
        VStack(spacing: 6) {
            HStack {
                Text("Budget \(budget.formatted())").reportText(.row)
                Spacer()
                Text("\(percent)% used, \(isOver ? "\((-left).formatted()) over" : "\(left.formatted()) left")").reportText(.row, isOver ? .danger : .textPrimary)
            }
            ZStack {
                ReportTicks(to: used).fill(isOver ? Color.danger : .accent)
                ReportTicks(from: used, to: 1).fill(Color.tick)
            }
            .frame(height: 10)
        }
    }
}

/// A category with its colour in the ring, its share and its amount.
struct ReportCategoryRow: View {
    static let percentWidth: CGFloat = 36, amountWidth: CGFloat = 84, swatchWidth: CGFloat = 16
    /// What a name can take of a row this wide.
    static func nameWidth(in width: CGFloat) -> CGFloat { width - percentWidth - amountWidth - swatchWidth - 8 }

    let color: Color
    let name: String
    let line: Stats.Line

    var body: some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color).frame(width: 8, height: 8).frame(width: Self.swatchWidth, alignment: .leading)
            Text(name).reportText(.body).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Text(line.percent ?? "").reportText(.body, .textSecondary).frame(width: Self.percentWidth, alignment: .trailing)
            ReportAmount(text: line.amount.formatted(), style: .strong).frame(width: Self.amountWidth, alignment: .trailing).padding(.leading, 8)
        }
        .frame(maxHeight: .infinity)
    }
}

/// An amount that gets smaller rather than being cut off.
struct ReportAmount: View {
    let text: String
    var style = ReportText.row
    var color = Color.textPrimary

    var body: some View { Text(text).reportText(style, color).lineLimit(1).minimumScaleFactor(0.5) }
}

/// Words on the left and an amount on the right.
struct ReportRow: View {
    let title: String
    var detail = ""
    let value: String
    var style = ReportText.body
    var valueColor = Color.textPrimary

    var body: some View {
        HStack(spacing: 8) {
            Text(title).reportText(style).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            if !detail.isEmpty { Text(detail).reportText(.body, .textSecondary).lineLimit(1) }
            ReportAmount(text: value, style: .strong, color: valueColor).frame(minWidth: 84, alignment: .trailing)
        }
        .frame(maxHeight: .infinity)
    }
}

/// Spending next to each other over time, with each amount above its column because paper can't be tapped.
struct ReportColumns: View {
    let columns: [Report.Column]
    /// The one the report is about. Nil in a year, where all of them are.
    let chosen: Period

    var body: some View {
        let highest = max(columns.map(\.amount).max() ?? .zero, Money(paise: 1)), hasChosen = columns.contains { $0.period == chosen }
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                let isChosen = !hasChosen || column.period == chosen
                VStack(spacing: 3) {
                    Text(column.amount == .zero ? " " : column.amount.wholeRupees).reportText(.tiny, isChosen ? .textPrimary : .textSecondary).lineLimit(1).minimumScaleFactor(0.5)
                    UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous).fill(isChosen ? Color.accent : .chartRest)
                        .frame(width: 20, height: max(Double(max(column.amount, .zero).paise) / Double(highest.paise) * 66, 1))
                    VStack(spacing: 0) {
                        Text(label(column.period)).reportText(.small, isChosen ? .textPrimary : .textSecondary)
                        Text(index == 0 || group(columns[index - 1].period) != group(column.period) ? group(column.period) : " ").reportText(.tiny, .textSecondary)
                    }
                    .lineLimit(1)
                }
                .padding(.horizontal, 1)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private func label(_ period: Period) -> String {
        if case .week(let monday) = period { return "\(monday.day)" }
        return period.firstDay.date().formatted(.dateTime.month(.abbreviated))
    }

    private func group(_ period: Period) -> String {
        if case .week(let monday) = period { return monday.date().formatted(.dateTime.month(.abbreviated)) }
        return "\(period.firstDay.year)"
    }
}

// MARK: Entries

/// A day and its totals. Repeated where the day goes on to another page.
struct ReportDayHeader: View {
    static let height: CGFloat = 27
    let day: DayEntries
    let isContinued: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("\(day.day.day)").reportText(.figure)
                Text(day.day.date().formatted(.dateTime.weekday(.abbreviated))).reportText(.small, day.day.weekdayColor).fontWeight(.semibold)
                    .padding(.horizontal, 5).padding(.vertical, 2).background(day.day.weekdayBackground, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                Text(day.day.inMonth.title + (isContinued ? ", continued" : "")).reportText(.small, .textSecondary)
                Spacer()
                if day.received != .zero { ReportAmount(text: day.received.formatted(), color: .income).padding(.trailing, 12) }
                ReportAmount(text: day.spent.formatted(), style: .strong)
            }
            .frame(maxHeight: .infinity)
            Color.cardBorder.frame(height: 1)
        }
    }
}

/// One entry as in the daily list: category, then the note with its account below, then the amount.
struct ReportEntry {
    static let categoryWidth: CGFloat = 122, noteWidth: CGFloat = 281, amountWidth: CGFloat = 92

    let entry: LedgerEntry
    let main: String
    let sub: String
    let title: String
    let details: String
    let account: String

    @MainActor init(_ entry: LedgerEntry, in store: MoneyStore) {
        let own = entry.categoryID.flatMap { store.categories[$0] }, parent = own?.parentID.flatMap { store.categories[$0] }
        self.entry = entry
        main = (parent ?? own)?.emojiAndName ?? (entry.kind == .transfer ? "Transfer" : "No category")
        sub = parent == nil ? "" : own?.emojiAndName ?? ""
        title = [entry.note, entry.details, entry.kind.title].first { !$0.isEmpty }!
        details = entry.note.isEmpty ? "" : entry.details
        account = [store.accountNames(of: entry), entry.kind == .refund ? "refund" : nil, store.emiText(of: entry), entry.fee > .zero ? "fee \(entry.fee.formatted())" : nil,
                   entry.original?.text(for: entry.amount)].compactMap(\.self).joined(separator: ", ")
    }

    var height: CGFloat {
        let left = ReportText.small.height(of: main, width: Self.categoryWidth) + ReportText.small.height(of: sub, width: Self.categoryWidth)
        let middle = ReportText.row.height(of: title, width: Self.noteWidth) + ReportText.small.height(of: details, width: Self.noteWidth)
            + ReportText.small.height(of: account, width: Self.noteWidth)
        return max(left, middle) + 6
    }
}

struct ReportEntryRow: View {
    let row: ReportEntry

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) { text(row.main, .small, .textSecondary); text(row.sub, .small, .textSecondary) }
                .frame(width: ReportEntry.categoryWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) { text(row.title, .row, .textPrimary); text(row.details, .small, .textSecondary); text(row.account, .small, .textSecondary) }
                .frame(width: ReportEntry.noteWidth, alignment: .leading)
            amount.frame(width: ReportEntry.amountWidth, alignment: .trailing)
        }
        .padding(.top, 4)
    }

    @ViewBuilder private func text(_ text: String, _ style: ReportText, _ color: Color) -> some View {
        if !text.isEmpty { Text(text).reportText(style, color).lineLimit(ReportText.mostLines).fixedSize(horizontal: false, vertical: true) }
    }

    /// The price of something on EMI is grey like a transfer, because only its instalments are spending.
    private var amount: some View {
        let isIn = row.entry.kind == .income || row.entry.kind == .refund
        return ReportAmount(text: "\(isIn ? "+" : "")\(row.entry.amount.formatted())", color: isIn ? .income : row.entry.kind == .transfer || row.entry.isEMIPurchase ? .textSecondary : .textPrimary)
    }
}

// MARK: Balances

/// A card, or cards that share a limit. Without a line it names the columns.
struct ReportCardRow: View {
    static let columnWidth: CGFloat = 92
    var card: Report.Balances.Line?

    var body: some View {
        HStack(spacing: 0) {
            if let card {
                Text(card.name).reportText(.body).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if let line = card.line {
                    ReportAmount(text: line.limit.formatted(), style: .body, color: .textSecondary).frame(width: Self.columnWidth, alignment: .trailing)
                    ReportAmount(text: line.left.formatted(), style: .body).frame(width: Self.columnWidth, alignment: .trailing)
                    ReportAmount(text: line.dues.formatted(), style: .strong).frame(width: Self.columnWidth, alignment: .trailing)
                } else {
                    Text("Not set yet").reportText(.body, .textSecondary)
                }
            } else {
                Spacer()
                ForEach(["Limit", "Left", "Owed"], id: \.self) { Text($0).reportText(.small, .textSecondary).frame(width: Self.columnWidth, alignment: .trailing) }
            }
        }
        .frame(maxHeight: .infinity)
    }
}
