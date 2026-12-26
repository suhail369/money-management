import MoneyCore
import MoneyStorage
import SwiftUI

extension Money {
    /// Nothing to pay is said in words.
    var asPrice: String { self == .zero ? "Free" : formatted() }
}

/// The price in the large text of a sheet.
struct PriceText: View {
    let price: Money

    var body: some View {
        if price > .zero { AmountText(amount: price) } else { Text("Free").textStyle(.bigNumber).foregroundStyle(Color.textPrimary) }
    }
}

extension MoneyStore {
    /// The day of a payment, which is never in the past. Such as `Mon 28 Dec`, or `10 Nov 2027` when it is far away. It stays on one line.
    func text(ofComing day: Day) -> String {
        ((1...180).contains(today.days(until: day)) ? day.nearTitle : day.title(today: today)).replacingOccurrences(of: " ", with: "\u{a0}")
    }

    /// Such as `Renews in 3 days`.
    func renewalText(of rule: RepeatRule) -> String { "\(rule.isFree ? "First payment" : "Renews") \(renewalWhen(of: rule))" }

    /// Such as `in 3 days`.
    func renewalWhen(of rule: RepeatRule) -> String {
        switch today.days(until: rule.renewal) {
        case ..<1: "today"
        case 1: "tomorrow"
        case let days: "in \(days) days"
        }
    }

    func subscriptionFacts(of rule: RepeatRule) -> [(title: String, value: String)] {
        guard let subscription = rule.subscription else { return [] }
        let discount = switch (subscription.discount, rule.discountEnd) {
        case (nil, _): "No"
        case (_, nil): "Ended"
        case _ where rule.isFree: "Free until then"
        case (let discount?, _): "Yes, \((discount.fullPrice - rule.entry.amount).formatted()) off"
        }
        // A cheaper payment before the renewal costs less than the renewal does. A free one is no payment.
        let next = rule.isFree ? rule.renewal : rule.next
        return [("Started", subscription.since.fullTitle), ("Next payment", "\(rule.amount(on: next).formatted()), \(text(ofComing: next))"),
                ("Discount", discount), ("Renewal price", rule.renewalAmount.formatted()), ("Renewal date", text(ofComing: rule.renewal))]
    }
}

extension RepeatRule {
    var isFree: Bool { currentAmount == .zero }

    /// Such as `₹199 instead of ₹99`, or `₹199 every month`. Nil when the price stays.
    var priceRise: String? { discountEnd == nil ? nil : "\(renewalAmount.formatted()) \(isFree ? frequency.titleInside : "instead of \(entry.amount.formatted())")" }
}

/// One subscription with all its dates and prices. A red line down its side when it renews soon.
struct SubscriptionCard: View {
    @Environment(MoneyStore.self) private var store
    let rule: RepeatRule
    let isSoon: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PayingHeader(name: store.title(of: rule.entry), amount: rule.currentAmount, often: rule.isFree ? "until \(store.text(ofComing: rule.renewal))" : rule.frequency.titleInside) { SubscriptionIcon(rule: rule) }
            if isSoon { RenewalAlert(rule: rule) }
            VStack(spacing: 7) {
                ForEach(store.subscriptionFacts(of: rule), id: \.title) { fact in
                    DetailLine(title: fact.title, value: fact.value, color: isSoon && fact.title == "Renewal date" ? .danger : .textPrimary)
                }
            }
            if let paused = store.pauseText(of: rule) { Text(paused).textStyle(.label).foregroundStyle(Color.warning) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .modifier(RedLine(isOn: isSoon))
        .accessibilityElement(children: .combine)
    }
}

/// The top of a card for something paid again and again: what it is, how much and how often. The price goes below a name that is too long.
struct PayingHeader<Icon: View>: View {
    let name: String
    let amount: Money
    let often: String
    @ViewBuilder let icon: Icon

    var body: some View {
        HStack(spacing: 12) {
            icon
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { title.lineLimit(1); Spacer(minLength: 0); price(.trailing) }
                VStack(alignment: .leading, spacing: 2) { title; price(.leading) }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var title: some View { Text(name).textStyle(.title).foregroundStyle(Color.textPrimary).multilineTextAlignment(.leading) }

    private func price(_ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 1) {
            Text(amount.asPrice).textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.textPrimary)
            Text(often).textStyle(.caption).foregroundStyle(Color.textSecondary)
        }
        .lineLimit(1)
    }
}

private struct SubscriptionIcon: View {
    @Environment(MoneyStore.self) private var store
    let rule: RepeatRule

    var body: some View {
        switch store.icon(of: rule.entry) {
        case .emoji(let emoji): EmojiTile(text: emoji)
        case .symbol: IconTile(symbol: "play.square.stack.fill", color: .iconViolet, shape: .round)
        }
    }
}

/// Says in red when it renews, and what changes. With a sign and words, because not everyone sees the colour.
struct RenewalAlert: View {
    @Environment(MoneyStore.self) private var store
    let rule: RepeatRule

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(store.renewalText(of: rule)).fontWeight(.semibold)
                if let rise = rule.priceRise { Text("Then \(rise)") }
            }
        }
        .textStyle(.body)
        .foregroundStyle(Color.danger)
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.dangerBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A red line down the left side of a card.
struct RedLine: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        content.overlay(alignment: .leading) {
            if isOn { Rectangle().fill(Color.dangerMark).frame(width: 5) }
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }
}
