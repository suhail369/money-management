import Foundation

/// A financial year of a loan, from April to March.
public struct LoanYear: Identifiable, Hashable, Sendable {
    /// The year its April is in.
    public let startYear: Int
    public let interest: Money
    public let paid: Money
    public let owedAtEnd: Money
    public var id: Int { startYear }
    /// What the payments took off the loan itself.
    public var principal: Money { paid - interest }
    /// Such as `2027–28`.
    public var title: String { Self.title(startYear) }
    static func title(_ startYear: Int) -> String { "\(startYear)–\((startYear + 1) % 100 < 10 ? "0" : "")\((startYear + 1) % 100)" }
    static func startYear(of day: Day) -> Int { day.month < 4 ? day.year - 1 : day.year }

    public init(startYear: Int, interest: Money, paid: Money, owedAtEnd: Money) { (self.startYear, self.interest, self.paid, self.owedAtEnd) = (startYear, interest, paid, owedAtEnd) }
}

/// How a loan ends when its payments go on like this.
public struct LoanOutlook: Hashable, Sendable {
    public let closes: Day
    public let emisLeft: Int
    /// Everything that is still to pay from now on, and the interest in it.
    public let paid: Money
    public let interest: Money
    public let years: [LoanYear]
}

public enum LoanFuture: Hashable, Sendable {
    case closes(LoanOutlook)
    /// The payments don't even cover the interest, or need more than a century.
    case never
    case paidOff

    public var outlook: LoanOutlook? { if case .closes(let outlook) = self { outlook } else { nil } }
}

/// Money paid to a loan besides the EMI.
public struct ExtraPayment: Hashable, Sendable {
    public var amount: Money
    /// Nil for one payment.
    public var frequency: Frequency?
    public var first: Day

    public init(_ amount: Money, _ frequency: Frequency?, from first: Day) { (self.amount, self.frequency, self.first) = (amount, frequency, first) }
}

/// What the calculator changes, to see what would happen. Nothing of it is saved.
public struct LoanChange: Hashable, Sendable {
    public var emi: Money?
    /// By how many percent the EMI grows each January.
    public var emiRise: Int
    public var rate: LoanRate?
    public var extra: ExtraPayment?
    /// Without the extra payments there are now.
    public var dropsExtras: Bool

    public init(emi: Money? = nil, emiRise: Int = 0, rate: LoanRate? = nil, extra: ExtraPayment? = nil, dropsExtras: Bool = false) {
        (self.emi, self.emiRise, self.rate, self.extra, self.dropsExtras) = (emi, emiRise, rate, extra, dropsExtras)
    }
}

/// Another way to pay a loan off sooner, with what it saves compared to now.
public struct LoanWay: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case extra(Money, Frequency?), doubleExtras, oneMoreEMI, roundedEMI(Money), raisedEMI(percent: Int)
    }

    public let kind: Kind
    public let change: LoanChange
    public let saved: Money
    public let monthsSooner: Int
    public var id: Kind { kind }
}

/// The account that pays has less than the next EMI takes.
public struct LoanShortfall: Hashable, Sendable {
    public let accountID: UUID
    public let day: Day
    public let emi: Money
    public let missing: Money

    public init(accountID: UUID, day: Day, emi: Money, missing: Money) { (self.accountID, self.day, self.emi, self.missing) = (accountID, day, emi, missing) }
}

/// One payment that comes back, as the days go by.
private struct PaymentStream {
    let frequency: Frequency?
    let start: Day
    /// Nothing comes after this day.
    let last: Day?
    var next: Day?
    var amount: Money
    var isEMI = false
    /// By how many percent it grows each January.
    var rise = 0
    /// Until the first one, it can still change how things go.
    private(set) var hasBegun = false

    init(_ amount: Money, _ frequency: Frequency?, start: Day, after day: Day, last: Day? = nil, isEMI: Bool = false, rise: Int = 0) {
        (self.amount, self.frequency, self.start, self.last, self.isEMI, self.rise) = (amount, frequency, start, last, isEMI, rise)
        next = inTime(frequency.map { $0.first(from: start, after: day) } ?? (start > day ? start : nil))
    }

    private func inTime(_ day: Day?) -> Day? { day.flatMap { day in last.map { day > $0 } ?? false ? nil : day } }

    mutating func moveOn() {
        guard let day = next else { return }
        hasBegun = true
        next = inTime(frequency?.first(from: start, after: day))
        if rise > 0, let next, next.year > day.year { amount = Money(paise: amount.paise * Int64(100 + rise) / 100).inWholeRupees }
    }
}

extension Ledger {
    /// The payments to a loan that add themselves. The EMI is first.
    public func payments(to loanID: UUID) -> [RepeatRule] {
        let emiID = Loan.emiRuleID(of: loanID)
        return repeats.filter { $0.entry.toAccountID == loanID }.sorted { a, b in a.id == emiID && b.id != emiID }
    }

    /// The EMI as a payment that adds itself. Nil while the user adds it by hand.
    public func emiRule(of loanID: UUID) -> RepeatRule? { repeats.first { $0.id == Loan.emiRuleID(of: loanID) && $0.entry.toAccountID == loanID } }

    /// The day of the next EMI after `day`.
    public func nextEMI(of loan: Loan, after day: Day) -> Day {
        emiRule(of: loan.id).map { $0.frequency.first(from: $0.start, after: max(day, $0.doneThrough)) }
            // January has 31 days, so counting from there keeps an EMI on the 31st at the end of each month.
            ?? Frequency.monthly.first(from: Day(day.year, 1, loan.emiDay), after: max(day, loan.firstEMI?.adding(days: -1) ?? day))
    }

    /// When a loan closes and what it still costs, with the payments there are now or with a change. Nil without details or a confirmed figure.
    public func future(of loanID: UUID, on day: Day, _ change: LoanChange = LoanChange()) -> LoanFuture? {
        guard var loan = loansByID[loanID] else { return nil }
        if let rate = change.rate { loan.setRate(rate) }
        guard var run = run(of: loan, through: day) else { return nil }
        guard run.owed > .zero else { return .paidOff }

        var streams = streams(of: loan, after: day, change), before = run.interest, paid = Money.zero, emis = 0, years: [LoanYear] = []
        let firstOwed = run.owed, lastRate = loan.rates.last?.from ?? day
        var owedLastYear: Money?
        while run.day.year - day.year <= 100 {
            // To the end of a financial year, and then the next one.
            let first = run.day.adding(days: 1), startYear = LoanYear.startYear(of: first), end = Month(startYear + 1, 3).lastDay
            var paidThisYear = Money.zero
            func close(_ owed: Money) {
                years.append(LoanYear(startYear: startYear, interest: run.interest - before, paid: paidThisYear, owedAtEnd: owed))
                before = run.interest
                paid += paidThisYear
            }
            while let place = streams.indices.filter({ streams[$0].next.map { $0 <= end } ?? false }).min(by: { streams[$0].next! < streams[$1].next! }) {
                let payment = streams[place], payDay = payment.next!
                run.pass(through: payDay.adding(days: -1))
                let amount = min(payment.amount, run.toClose)
                run.take(-amount)
                paidThisYear += amount
                if payment.isEMI { emis += 1 }
                streams[place].moveOn()
                if run.owed == .zero, run.toClose == .zero {
                    close(.zero)
                    return .closes(LoanOutlook(closes: payDay, emisLeft: emis, paid: paid, interest: years.map(\.interest).sum(), years: years))
                }
            }
            run.pass(through: end)
            close(run.owed)
            // More is owed than a year ago, and nothing is coming that could change that.
            let isSettled = run.day > lastRate && streams.allSatisfy { ($0.hasBegun || $0.next == nil) && $0.rise == 0 }
            if isSettled, let owedLastYear, run.owed >= owedLastYear { return .never }
            if run.owed.paise / 8 > firstOwed.paise { return .never }
            owedLastYear = isSettled ? run.owed : nil
        }
        return .never
    }

    private func streams(of loan: Loan, after day: Day, _ change: LoanChange) -> [PaymentStream] {
        let rule = emiRule(of: loan.id)
        // One on a hidden account adds nothing, but the EMI itself goes on.
        let others = change.dropsExtras ? [] : payments(to: loan.id).filter { $0.id != rule?.id && !isPaused($0) }
        var streams = [PaymentStream(change.emi ?? rule?.entry.amount ?? loan.emi, rule?.frequency ?? .monthly, start: rule?.start ?? Day(day.year, 1, loan.emiDay),
                                     after: max(day, rule?.doneThrough ?? loan.firstEMI?.adding(days: -1) ?? day), isEMI: true, rise: change.emiRise)]
        streams += others.map { PaymentStream($0.entry.amount, $0.frequency, start: $0.start, after: max(day, $0.doneThrough), last: $0.last) }
        // Entered for a later day by hand.
        streams += entries.filter { $0.toAccountID == loan.id && $0.day > day }.map { PaymentStream($0.amount, nil, start: $0.day, after: day) }
        if let extra = change.extra { streams.append(PaymentStream(extra.amount, extra.frequency, start: extra.first, after: day)) }
        return streams
    }

    // MARK: Planning

    /// The smallest extra payment, in whole hundreds, that closes a loan by the end of a month. Nothing when it closes by then anyway, and nil when no amount is enough.
    public func extraNeeded(toClose loanID: UUID, by goal: Month, _ frequency: Frequency?, from first: Day, on day: Day, dropsExtras: Bool = false, rate: LoanRate? = nil) -> Money? {
        func isInTime(_ hundreds: Int64) -> Bool {
            let extra = hundreds > 0 ? ExtraPayment(Money(rupees: hundreds * 100), frequency, from: first) : nil
            guard let closes = future(of: loanID, on: day, LoanChange(rate: rate, extra: extra, dropsExtras: dropsExtras))?.outlook?.closes else { return false }
            return closes.inMonth <= goal
        }
        guard let owed = owed(on: loanID, day), owed > .zero else { return nil }
        if isInTime(0) { return .zero }
        // Twice what is owed closes it with the first payment, so if that is too late, everything is.
        var tooLittle: Int64 = 0, enough = owed.paise / 5_000 + 1
        guard isInTime(enough) else { return nil }
        while enough - tooLittle > 1 {
            let middle = (enough + tooLittle) / 2
            if isInTime(middle) { enough = middle } else { tooLittle = middle }
        }
        return Money(rupees: enough * 100)
    }

    /// A few ways to pay a loan off sooner that fit its size, the largest saving first.
    public func waysToSave(on loanID: UUID, today: Day) -> [LoanWay] {
        guard let loan = loansByID[loanID], let now = future(of: loanID, on: today)?.outlook, let owed = owed(on: loanID, today) else { return [] }
        let emi = emiRule(of: loanID)?.entry.amount ?? loan.emi, nextEMI = nextEMI(of: loan, after: today)
        let extras = payments(to: loanID).filter { $0.id != loan.emiRuleID && !isPaused($0) }
        // Round amounts of up to half the EMI, the two largest.
        let amounts = [500, 1_000, 2_000, 5_000, 10_000, 20_000, 50_000, 100_000].map { Money(rupees: $0) }.filter { $0.paise * 2 <= emi.paise }.suffix(2)
        let once = [10_000, 50_000, 100_000, 500_000].map { Money(rupees: $0) }.last { $0.paise * 10 <= owed.paise }

        var tries: [(LoanWay.Kind, LoanChange)] = amounts.map { (.extra($0, .monthly), LoanChange(extra: ExtraPayment($0, .monthly, from: nextEMI))) }
        if let once { tries.append((.extra(once, nil), LoanChange(extra: ExtraPayment(once, nil, from: today.adding(days: 1))))) }
        // Only one payment can be added here, and it goes on until the end. So this is for the usual case of one that does too.
        if extras.count == 1, let extra = extras.first, extra.last == nil {
            tries.append((.doubleExtras, LoanChange(extra: ExtraPayment(extra.entry.amount, extra.frequency, from: extra.next))))
        }
        let april = Day(nextEMI.month <= 4 ? nextEMI.year : nextEMI.year + 1, 4, min(nextEMI.day, 30))
        tries.append((.oneMoreEMI, LoanChange(extra: ExtraPayment(emi, .yearly, from: april))))
        let step: Int64 = emi.paise >= 1_000_000 ? 500_000 : 50_000, rounded = Money(paise: (emi.paise / step + 1) * step)
        // Not when it is the same as one of the round amounts.
        if !amounts.contains(rounded - emi) { tries.append((.roundedEMI(rounded), LoanChange(emi: rounded))) }
        tries.append((.raisedEMI(percent: 5), LoanChange(emiRise: 5)))

        return tries.compactMap { kind, change in
            guard let then = future(of: loanID, on: today, change)?.outlook else { return nil }
            let way = LoanWay(kind: kind, change: change, saved: now.interest - then.interest, monthsSooner: then.closes.inMonth.months(until: now.closes.inMonth))
            return way.saved > .zero && way.monthsSooner > 0 ? way : nil
        }
        .sorted { ($0.saved, $0.monthsSooner) > ($1.saved, $1.monthsSooner) }
    }

    /// Nil when the account that pays the EMI has enough for the next one, with everything that comes in and goes out by then. Also when its balance isn't known.
    public func shortfall(of loanID: UUID, on day: Day) -> LoanShortfall? {
        guard let loan = loansByID[loanID], let rule = emiRule(of: loanID), !isPaused(rule), let owed = owed(on: loanID, day), owed > .zero else { return nil }
        let next = nextEMI(of: loan, after: day), accountID = rule.entry.accountID
        let coming = capped(repeats.filter { !isPaused($0) && $0.entry.uses(accountID) }.flatMap { $0.entries(through: next) }.filter { $0.day > day })
        let later = Ledger(accounts: accounts, entries: entries.filter { $0.uses(accountID) } + coming, checkpoints: checkpoints)
        guard let balance = later.balance(of: accountID, on: next), balance.isNegative, let emi = coming.first(where: { $0.repeatID == rule.id })?.amount else { return nil }
        return LoanShortfall(accountID: accountID, day: next, emi: emi, missing: min(-balance, emi))
    }
}

extension Month {
    /// Below zero when the other one is earlier.
    public func months(until other: Month) -> Int { (other.year - year) * 12 + other.month - month }
}
