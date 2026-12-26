import Foundation

/// What makes a repeating expense a subscription.
public struct Subscription: Hashable, Sendable {
    public struct Discount: Hashable, Sendable {
        /// What each payment costs without it.
        public var fullPrice: Money
        /// Payments on this day or later cost the full price.
        public var from: Day

        public init(fullPrice: Money, from: Day) { (self.fullPrice, self.from) = (fullPrice, from) }
    }

    /// The day the user signed up, which can be long before the app knew about it.
    public var since: Day
    public var discount: Discount?
    /// The one used to sign up.
    public var email: String
    public var notes: String

    public init(since: Day, discount: Discount? = nil, email: String = "", notes: String = "") {
        (self.since, self.discount, self.email, self.notes) = (since, discount, email, notes)
    }
}

extension RepeatRule {
    /// What a payment on this day costs.
    public func amount(on day: Day) -> Money {
        guard let discount = subscription?.discount, day >= discount.from else { return entry.amount }
        return discount.fullPrice
    }

    public var nextAmount: Money { amount(on: next) }

    /// The day of the first payment at the full price, while that is still to come. Nil without a discount.
    public var discountEnd: Day? {
        guard let discount = subscription?.discount else { return nil }
        let day = frequency.first(from: start, after: discount.from.adding(days: -1))
        return day > doneThrough ? day : nil
    }

    /// What it costs now. The cheap first year of a yearly one lasts until its next payment.
    public var currentAmount: Money { discountEnd == nil ? subscription?.discount?.fullPrice ?? entry.amount : entry.amount }

    /// The payment to know about in time: the first at the full price, or else the next one.
    public var renewal: Day { discountEnd ?? next }
    public var renewalAmount: Money { amount(on: renewal) }

    /// The same payments as an ordinary repeating entry. That has one price, so it takes the one of the next payment. It can't be free.
    public var withoutSubscription: RepeatRule {
        var rule = self
        (rule.subscription, rule.entry.amount) = (nil, nextAmount > .zero ? nextAmount : renewalAmount)
        return rule
    }
}

extension Frequency {
    private var perYear: Int {
        switch self {
        case .daily: 365
        case .weekdays: 261
        case .weekends: 104
        case .weekly: 52
        case .twoWeekly: 26
        case .fourWeekly: 13
        case .monthly, .monthEnd: 12
        case .twoMonthly: 6
        case .threeMonthly: 4
        case .fourMonthly: 3
        case .sixMonthly: 2
        case .yearly: 1
        }
    }

    func inAYear(_ amount: Money) -> Money { amount * perYear }

    /// How many days before a payment to warn. At most halfway to the one before, or else something is always coming up.
    public func warningDays(_ days: Int) -> Int {
        switch self {
        case .daily, .weekdays, .weekends: 0
        case .weekly, .twoWeekly, .fourWeekly: min(days, 364 / perYear / 2)
        // The shortest months have 28 days.
        default: min(days, 28 * 12 / perYear / 2)
        }
    }
}

/// What all subscriptions cost together. Without family accounts, like every total, and without paused ones.
public struct SubscriptionTotals: Hashable, Sendable {
    /// Those that aren't paused, also on family accounts.
    public var count = 0
    public var perYear = Money.zero
    /// The same once no discount is left.
    public var perYearLater = Money.zero
    public var hasFamily = false

    /// A yearly one counts for a twelfth.
    public var perMonth: Money { Self.month(of: perYear) }
    public var perMonthLater: Money { Self.month(of: perYearLater) }

    private static func month(of year: Money) -> Money { Money(paise: (year.paise + 6) / 12) }
}

/// Everything bought on EMI.
public struct EMIList: Hashable, Sendable {
    /// With instalments still to come. The one with the nearest is first.
    public var running: [EMIPlan] = []
    /// The one that ended last is first.
    public var finished: [EMIPlan] = []
    /// The next instalment of each together. Without family cards, like every total.
    public var perMonth = Money.zero
    /// All instalments still to come.
    public var left = Money.zero
    public var hasFamily = false
}

extension Ledger {
    public var subscriptions: [RepeatRule] { repeats.filter { $0.subscription != nil } }

    /// Subscriptions to warn about on `day`, the nearest renewal first.
    public func renewingSoon(within days: Int, on day: Day) -> [RepeatRule] {
        subscriptions.filter { rule in
            let warning = rule.frequency.warningDays(days)
            return warning > 0 && day.days(until: rule.renewal) <= warning && !isPaused(rule)
        }
        .sorted { ($0.renewal, $0.createdAt) < ($1.renewal, $1.createdAt) }
    }

    public var subscriptionTotals: SubscriptionTotals {
        var totals = SubscriptionTotals()
        for rule in subscriptions where !isPaused(rule) {
            totals.count += 1
            guard account(rule.entry.accountID)?.owner != .family else {
                totals.hasFamily = true
                continue
            }
            totals.perYear += rule.frequency.inAYear(rule.currentAmount)
            totals.perYearLater += rule.frequency.inAYear(rule.renewalAmount)
        }
        return totals
    }

    /// Everything bought on EMI, except on hidden cards.
    public func emis(on day: Day) -> EMIList {
        var list = EMIList(), next: [UUID: Day] = [:]
        for plan in plans {
            guard let card = account(plan.cardID), !card.isHidden else { continue }
            let left = plan.instalments(after: day)
            guard let first = left.first else {
                list.finished.append(plan)
                continue
            }
            list.running.append(plan)
            next[plan.id] = first.day
            guard card.owner != .family else {
                list.hasFamily = true
                continue
            }
            list.perMonth += first.amount
            list.left += left.map(\.amount).sum()
        }
        list.running.sort { (next[$0.id]!, $0.createdAt) < (next[$1.id]!, $1.createdAt) }
        list.finished.sort { ($0.lastDay, $0.createdAt) > ($1.lastDay, $1.createdAt) }
        return list
    }
}

extension EMIPlan {
    /// The day of the last instalment.
    public var lastDay: Day { firstDay.adding(months: count - 1) }
}

// MARK: - The form

public enum SubscriptionProblem: LocalizedError, Equatable {
    case nameMissing, priceMissing, accountMissing, fullPriceMissing, fullPriceTooLow, endedBeforeItStarted

    public var errorDescription: String? {
        switch self {
        case .nameMissing: "Enter a name."
        case .priceMissing: "Enter what each payment costs now. If it is free at first, enter 0, turn on the discount and enter the price after it."
        case .accountMissing: "Choose the account or card that pays."
        case .fullPriceMissing: "Enter the price after the discount."
        case .fullPriceTooLow: "The price after the discount must be higher than the price now."
        case .endedBeforeItStarted: "It can't have ended before it started."
        }
    }
}

/// What the subscription form edits.
public struct SubscriptionDraft: Hashable, Sendable {
    public let id: UUID
    /// Not one that is there already, also not as a repeating entry.
    public let isNew: Bool
    public var name = ""
    /// Zero while it is free, which needs a discount.
    public var price: Money?
    public var frequency = Frequency.monthly
    public var since: Day
    /// Nil follows from the day it started.
    public var next: Day?
    public var hasDiscount = false
    public var fullPrice: Money?
    /// Nil is the next payment after today.
    public var fullPriceFrom: Day?
    public var accountID: UUID?
    public var categoryID: UUID?
    public var email = ""
    public var notes = ""

    /// The first day the next payment can be on. Whatever is due today on one that is there was added already.
    public func earliestNext(today: Day) -> Day { isNew ? today : today.adding(days: 1) }

    public func nextDay(today: Day) -> Day {
        let earliest = earliestNext(today: today)
        guard let next else { return frequency.first(from: since, after: earliest.adding(days: -1)) }
        let start = max(next, earliest)
        return frequency.first(from: start, after: start.adding(days: -1))
    }

    /// The day the full price starts. A payment today still has the discount, until the user says otherwise.
    public func fullPriceDay(today: Day) -> Day {
        if let fullPriceFrom { return fullPriceFrom }
        let next = nextDay(today: today)
        return next > today ? next : frequency.first(from: self.next == nil ? since : next, after: today)
    }

    /// What it saves. `old` is the one it changes, which can also be an ordinary repeating entry.
    public func rule(replacing old: RepeatRule?, now: Date, today: Day) throws -> RepeatRule {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw SubscriptionProblem.nameMissing }
        guard let price, price > .zero || hasDiscount else { throw SubscriptionProblem.priceMissing }
        guard let accountID else { throw SubscriptionProblem.accountMissing }
        let nextDay = nextDay(today: today)
        var subscription = Subscription(since: since, email: email.trimmingCharacters(in: .whitespacesAndNewlines), notes: notes.trimmingCharacters(in: .whitespacesAndNewlines))
        if hasDiscount {
            guard let fullPrice, fullPrice > .zero else { throw SubscriptionProblem.fullPriceMissing }
            guard fullPrice > price else { throw SubscriptionProblem.fullPriceTooLow }
            subscription.discount = Subscription.Discount(fullPrice: fullPrice, from: fullPriceDay(today: today))
        }
        var entry = old?.entry ?? EntryTemplate(kind: .expense, amount: price, accountID: accountID)
        (entry.amount, entry.accountID, entry.categoryID, entry.note) = (price, accountID, categoryID, name)
        var rule = old?.changed(to: entry, RepeatTerms(frequency, next: nextDay), today: today)
            // Counted from the first day, so that one of the 31st goes back to it after a short month.
            ?? RepeatRule(id: id, createdAt: now, entry: entry, frequency: frequency, start: next == nil ? since : nextDay, doneThrough: nextDay.adding(days: -1))
        rule.subscription = subscription
        return rule
    }
}

extension Ledger {
    /// Paid from the account used last.
    public func newSubscription(on day: Day, id: UUID = UUID()) -> SubscriptionDraft {
        var draft = SubscriptionDraft(id: id, isNew: true, since: day)
        draft.accountID = self.draft(.expense, on: day).accountID
        return draft
    }

    /// To change a subscription, or to make a repeating expense one.
    public func draft(subscription rule: RepeatRule) -> SubscriptionDraft {
        var draft = SubscriptionDraft(id: rule.id, isNew: false, since: rule.subscription?.since ?? min(rule.start, Day(rule.createdAt)))
        (draft.name, draft.price, draft.frequency, draft.next) = (rule.entry.note, rule.currentAmount, rule.frequency, rule.next)
        (draft.accountID, draft.categoryID) = (rule.entry.accountID, rule.entry.categoryID)
        (draft.email, draft.notes) = (rule.subscription?.email ?? "", rule.subscription?.notes ?? "")
        // One that has ended is simply the price by now.
        if rule.discountEnd != nil, let discount = rule.subscription?.discount { (draft.hasDiscount, draft.fullPrice, draft.fullPriceFrom) = (true, discount.fullPrice, discount.from) }
        return draft
    }
}
