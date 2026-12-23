import MoneyCore
import MoneyStorage
import SwiftUI

extension Day {
    /// Such as `Sat 26 Dec`, for days so close that the year is clear.
    var nearTitle: String { "\(date().formatted(.dateTime.weekday(.abbreviated))) \(shortDate)" }

    /// Such as `26 Dec`.
    var shortDate: String { date().formatted(.dateTime.day().month(.abbreviated)) }
}

extension Int {
    /// Such as `6th`.
    var ordinal: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: self as NSNumber) ?? "\(self)"
    }
}

extension String {
    /// To go on inside a sentence.
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

extension BillDays {
    var title: String { "Statement on the \(statement.ordinal), due on the \(due.ordinal)" }
}

extension Bill {
    var title: String { "Bill of \(statementDay.shortDate)" }

    func dueText(today: Day) -> String {
        switch daysLeft(on: today) {
        case ..<(-1): "\(-daysLeft(on: today)) days late, was due \(dueDay.nearTitle)"
        case -1: "1 day late, was due \(dueDay.nearTitle)"
        case 0: "Due today"
        case 1: "Due tomorrow"
        case let days: "In \(days) days, \(dueDay.nearTitle)"
        }
    }

    /// The words say it too, so colour is never the only sign.
    func dueColor(today: Day) -> Color {
        switch daysLeft(on: today) {
        case ..<0: .danger
        case ...3: .warning
        default: .textSecondary
        }
    }

    var paidText: String { paidOn.map { "Paid on \($0.nearTitle)" } ?? "Marked as paid" }
}

extension CardBills {
    var title: String { card.owner == .family ? "\(card.name), family" : card.name }
}

/// A card with its bill, or what is known about it.
struct BillRow: View {
    let title: String
    let detail: String
    var color = Color.textSecondary
    /// A second line that needs attention.
    var warning: String?
    var amount: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconTile(symbol: "creditcard.fill", color: .iconBlack)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { words; Spacer(minLength: 0); figure }
                    VStack(alignment: .leading, spacing: 2) { words; figure }.frame(maxWidth: .infinity, alignment: .leading)
                }
                if amount == nil { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textLargeMuted) }
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
            Text(detail).textStyle(.label).foregroundStyle(color)
            if let warning { Text(warning).textStyle(.label).foregroundStyle(Color.warning) }
        }
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder private var figure: some View {
        if let amount { Text(amount).textStyle(.row).foregroundStyle(Color.textPrimary).lineLimit(1) }
    }
}

extension BillRow {
    /// A bill that still has to be paid.
    init(due bills: CardBills, today: Day, action: @escaping () -> Void) {
        self.init(title: bills.title, detail: bills.latest.dueText(today: today), color: bills.latest.dueColor(today: today),
                  warning: bills.before == nil ? nil : "Check the bill before", amount: bills.latest.left.formatted(), action: action)
    }
}

/// Rows in one card, with lines between them.
struct RowCard<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { DashedLine() }
                row(item)
            }
        }
        .card(padding: 10)
    }
}
