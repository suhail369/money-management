import Foundation

/// The days of the month a card's statement comes out and has to be paid, as printed on the statement.
public struct BillDays: Hashable, Sendable {
    public let statement: Int
    public let due: Int
    /// When they were first entered. A bill that was due before this counts as paid.
    public var since: Day

    public init(statement: Int, due: Int, since: Day) {
        self.statement = min(max(statement, 1), 31)
        self.due = min(max(due, 1), 31)
        self.since = since
    }

    public func statementDay(in month: Month) -> Day { Self.day(statement, in: month) }

    /// When the statement of this month has to be paid. A due day that isn't after the statement day is in the next month.
    public func dueDay(in month: Month) -> Day { Self.day(due, in: due > statement ? month : month.next) }

    /// The month of the latest statement. It is out from the statement day itself.
    func latestMonth(on day: Day) -> Month { statementDay(in: day.inMonth) <= day ? day.inMonth : day.inMonth.previous }

    /// A shorter month uses its last day.
    static func day(_ number: Int, in month: Month) -> Day { Day(month.year, month.month, min(number, month.dayCount)) }
}

/// What the user said about one bill. It wins from what the app works out.
public struct BillAnswer: Identifiable, Hashable, Sendable {
    public let cardID: UUID
    /// The month of the statement.
    public let month: Month
    /// Nil uses the amount the app worked out. Below zero when the bank owes the user.
    public var amount: Money?
    /// Nil uses the card's due day.
    public var dueDay: Day?
    public var isPaid: Bool

    /// Always the same for a card and month, so there is never a second answer for one bill.
    public var id: UUID { UUID(hashing: "bill \(cardID.uuidString) \(month.year)-\(month.month)") }

    public init(cardID: UUID, month: Month, amount: Money? = nil, dueDay: Day? = nil, isPaid: Bool = false) {
        self.cardID = cardID
        self.month = month
        self.amount = amount
        self.dueDay = dueDay
        self.isPaid = isPaid
    }
}

/// One statement of a card.
public struct Bill: Identifiable, Hashable, Sendable {
    public enum Status: Hashable, Sendable { case nothing, due, paid }

    public let cardID: UUID
    /// The month of the statement.
    public let month: Month
    public let firstDay: Day
    public let statementDay: Day
    public let dueDay: Day
    /// What the entries on it add up to. Fees and interest of the bank aren't in it.
    public let counted: Money
    /// The last day counted, earlier than `statementDay` while the statement is still to come.
    public let lastCountedDay: Day
    /// Moved to the card from the statement day on, before the next statement.
    public let payments: Money
    let lastPayment: Day?
    let answer: BillAnswer?
    /// It was due before the card's days were entered, and nobody said it isn't paid.
    let isOld: Bool

    public var id: UUID { currentAnswer.id }
    public var amount: Money { answer?.amount ?? counted }
    /// Whether the bank's amount was typed in.
    public var isTyped: Bool { answer?.amount != nil }
    /// To change and save.
    public var currentAnswer: BillAnswer { answer ?? BillAnswer(cardID: cardID, month: month) }

    public var status: Status {
        if isOld { return .paid }
        if amount <= .zero { return .nothing }
        return answer?.isPaid == true || payments >= amount ? .paid : .due
    }

    public var left: Money { status == .due ? amount - payments : .zero }

    /// The day it was paid in full. Nil when it was only marked as paid.
    public var paidOn: Day? { status == .paid && payments >= amount ? lastPayment : nil }

    /// Below zero when it is late.
    public func daysLeft(on day: Day) -> Int { day.days(until: dueDay) }
}

/// A card's latest statement, and what goes on the next one.
public struct CardBills: Identifiable, Hashable, Sendable {
    public let card: Account
    public let latest: Bill
    /// Counted up to today.
    public let next: Bill
    /// The bill before the latest, when it was never marked as paid. The bank adds what is left of it to the latest one.
    public let before: Bill?

    public var id: UUID { card.id }
}

extension [CardBills] {
    /// Those with something to pay, first due first.
    public var toPay: [CardBills] { filter { $0.latest.status == .due }.sorted { ($0.latest.dueDay, $0.card.name) < ($1.latest.dueDay, $1.card.name) } }

    /// Without family cards, like every other total.
    public var leftToPay: Money { filter { $0.card.owner == .mine }.map(\.latest.left).sum() }
}

extension Ledger {
    /// Every card in use whose statement and due day are known, in account order.
    public func bills(on day: Day) -> [CardBills] { bills(for: cardsWithBills, on: day) }

    /// Nil when the card's days aren't known.
    public func bills(of cardID: UUID, on day: Day) -> CardBills? { bills(for: accounts.filter { $0.id == cardID }, on: day).first }

    /// What is on a bill, newest first. Together they are its `counted` amount, so the full price of something on EMI isn't one of them.
    public func entries(in bill: Bill) -> [LedgerEntry] {
        entries.filter { $0.accountID == bill.cardID && !$0.isEMIPurchase && bill.firstDay...bill.statementDay ~= $0.day && $0.day <= bill.lastCountedDay }
            .sorted { ($0.day, $0.createdAt) > ($1.day, $1.createdAt) }
    }

    private var cardsWithBills: [Account] { accounts.filter { !$0.isHidden } }

    private func bills(for cards: [Account], on day: Day) -> [CardBills] {
        // Three statements back is far enough for the bill before the latest.
        let recent = activity(of: cards, from: day.inMonth.adding(-3).firstDay)
        return cards.compactMap { card in
            guard card.group == .creditCard, let days = card.billDays else { return nil }
            let month = days.latestMonth(on: day), entries = recent[card.id] ?? []
            let latest = bill(of: card, days, month, entries, on: day)
            let before = bill(of: card, days, month.previous, entries, on: day)
            // Only one the app has shown. Paying the amount the app worked out doesn't settle it, because that leaves it out.
            let isAsked = days.since < latest.statementDay && before.status == .due && !latest.currentAnswer.isPaid && !latest.isTyped
            return CardBills(card: card, latest: latest, next: bill(of: card, days, month.next, entries, on: day), before: isAsked ? before : nil)
        }
    }

    /// The bills to remind of: the latest and the next two, with instalments still to come.
    func billsAhead(on day: Day) -> [(card: Account, bill: Bill)] {
        let cards = cardsWithBills, recent = activity(of: cards, from: day.inMonth.adding(-3).firstDay)
        return cards.flatMap { card -> [(card: Account, bill: Bill)] in
            guard card.group == .creditCard, let days = card.billDays else { return [] }
            let month = days.latestMonth(on: day)
            let coming = plans.filter { $0.cardID == card.id }.flatMap { $0.instalments(after: day) }
            return (0...2).map { (card, bill(of: card, days, month.adding($0), recent[card.id] ?? [], coming: coming, on: day)) }
        }
    }

    /// Entries from or to each card, looked through once for all of them.
    private func activity(of cards: [Account], from day: Day) -> [UUID: [LedgerEntry]] {
        let ids = Set(cards.filter { $0.billDays != nil }.map(\.id))
        var found: [UUID: [LedgerEntry]] = [:]
        guard !ids.isEmpty else { return found }
        for entry in entries where entry.day >= day {
            if ids.contains(entry.accountID) { found[entry.accountID, default: []].append(entry) }
            if let to = entry.toAccountID, ids.contains(to) { found[to, default: []].append(entry) }
        }
        return found
    }

    /// With `coming`, everything up to the statement day counts, not only up to `day`.
    private func bill(of card: Account, _ days: BillDays, _ month: Month, _ entries: [LedgerEntry], coming: [Instalment]? = nil, on day: Day) -> Bill {
        let first = days.statementDay(in: month.previous).adding(days: 1), last = days.statementDay(in: month), next = days.statementDay(in: month.next)
        let lastCounted = coming == nil ? min(last, day) : last
        var counted = (coming ?? []).filter { first...last ~= $0.day }.map(\.amount).sum()
        var payments = Money.zero, lastPayment: Day?
        for entry in entries {
            if entry.accountID == card.id, entry.day >= first, entry.day <= lastCounted { counted -= Self.moneyIn(entry, .from) }
            if entry.toAccountID == card.id, entry.day >= last, entry.day < next, entry.day <= day {
                payments += entry.amount
                lastPayment = max(lastPayment ?? entry.day, entry.day)
            }
        }
        let answer = billAnswers.first { $0.cardID == card.id && $0.month == month }
        let dueDay = answer?.dueDay ?? days.dueDay(in: month)
        return Bill(cardID: card.id, month: month, firstDay: first, statementDay: last, dueDay: dueDay, counted: counted, lastCountedDay: lastCounted,
                    payments: payments, lastPayment: lastPayment, answer: answer, isOld: answer == nil && dueDay < days.since)
    }
}
