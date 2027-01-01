import Foundation

/// What interest costs from a day on.
public struct LoanRate: Hashable, Codable, Sendable {
    public var from: Day
    /// In hundredths of a percent a year, so 810 is 8.10%.
    public var hundredths: Int

    public init(from: Day, hundredths: Int) { (self.from, self.hundredths) = (from, hundredths) }
}

/// The details of a loan. What is owed is confirmed on its account, like any balance, and its payments are entries.
public struct Loan: Identifiable, Hashable, Sendable {
    /// 50% a year.
    public static let highestRate = 5_000

    /// That of its account.
    public var id: UUID
    /// The most the bank agreed to lend. Nil when it isn't known.
    public var sanctioned: Money?
    /// What the bank has paid out so far.
    public var disbursed: Money
    /// The earliest first. A floating rate has more than one.
    public var rates: [LoanRate]
    public var emi: Money
    /// The day of the month. A shorter month has it on its last day.
    public var emiDay: Int
    public var firstEMI: Day?
    /// How many months the bank says are left, and the day it said so.
    public var bankMonths: Int?
    public var bankMonthsOn: Day?
    /// Whether the figure confirmed last has the interest of its month in it. Only asked around the end of a month.
    public var interestAnswer: InclusionChoice?
    /// What happened before the app knew this loan, the earliest first, as on the statements of the bank. Can be empty.
    public var history: [LoanLine]

    public init(id: UUID, sanctioned: Money? = nil, disbursed: Money, rates: [LoanRate], emi: Money, emiDay: Int, firstEMI: Day? = nil, bankMonths: Int? = nil, bankMonthsOn: Day? = nil,
                interestAnswer: InclusionChoice? = nil, history: [LoanLine] = []) {
        (self.id, self.sanctioned, self.disbursed, self.rates) = (id, sanctioned, disbursed, rates)
        (self.emi, self.emiDay, self.firstEMI) = (emi, emiDay, firstEMI)
        (self.bankMonths, self.bankMonthsOn, self.interestAnswer, self.history) = (bankMonths, bankMonthsOn, interestAnswer, history)
    }

    /// The repeating payment that is its EMI has this ID, so there is never more than one.
    public var emiRuleID: UUID { Self.emiRuleID(of: id) }
    public static func emiRuleID(of loanID: UUID) -> UUID { UUID(hashing: "EMI of loan \(loanID.uuidString)") }

    public func rate(on day: Day) -> Int { (rates.last { $0.from <= day } ?? rates.first)?.hundredths ?? 0 }

    /// Takes the place of one from the same day.
    public mutating func setRate(_ rate: LoanRate) { rates = (rates.filter { $0.from != rate.from } + [rate]).sorted { $0.from < $1.from } }

    /// From 0 to 1.
    public func paidOff(owed: Money) -> Double { disbursed > .zero ? min(max(Double((disbursed - owed).paise) / Double(disbursed.paise), 0), 1) : 0 }

    /// Banks add the interest in the night after the last day of a month. So around then it may or may not be in the figure they show.
    public static func asksAboutInterest(on day: Day) -> Bool { day.day <= 3 || day == day.inMonth.lastDay }

    /// What is most likely: on the last day it isn't in the figure yet, and on the days after it is.
    public static func usuallyHasInterest(on day: Day) -> Bool { day.day <= 3 }

    /// How many months the bank still counts. Nil when the user didn't enter it.
    public func bankMonthsLeft(on day: Day) -> Int? {
        guard let bankMonths, let bankMonthsOn else { return nil }
        return max(bankMonths - max(bankMonthsOn.inMonth.months(until: day.inMonth), 0), 0)
    }

    /// Such as `8.10%`.
    public static func text(ofRate hundredths: Int) -> String { "\(hundredths / 100).\(hundredths % 100 < 10 ? "0" : "")\(hundredths % 100)%" }

    /// What a bank asks each month to be paid off in this many, in whole rupees. Nil without a month.
    public static func emi(toClose owed: Money, in months: Int, rate hundredths: Int) -> Money? {
        guard months > 0, owed > .zero else { return nil }
        let rupees = Double(owed.paise) / 100, monthly = Double(hundredths) / 120_000
        let emi = monthly == 0 ? rupees / Double(months) : rupees * monthly / (1 - pow(1 + monthly, -Double(months)))
        return Money(rupees: Int64(emi.rounded(.up)))
    }

    /// As it is saved. Says what is wrong with it.
    public func checked() throws -> Loan {
        var loan = self
        loan.rates.sort { $0.from < $1.from }
        guard disbursed > .zero else { throw LoanProblem.disbursedMissing }
        if let sanctioned, sanctioned < disbursed { throw LoanProblem.moreThanSanctioned }
        guard !rates.isEmpty, rates.allSatisfy({ $0.hundredths >= 0 }) else { throw LoanProblem.rateMissing }
        guard rates.allSatisfy({ $0.hundredths <= Self.highestRate }) else { throw LoanProblem.rateTooHigh }
        guard emi > .zero else { throw LoanProblem.emiMissing }
        guard (1...31).contains(emiDay) else { throw LoanProblem.dayMissing }
        guard history.allSatisfy({ $0.amount > .zero }), zip(history, history.dropFirst()).allSatisfy({ $0.day <= $1.day }) else { throw LoanProblem.historyWrong }
        if let bankMonths, bankMonths <= 0 { (loan.bankMonths, loan.bankMonthsOn) = (nil, nil) }
        return loan
    }
}

public enum LoanProblem: LocalizedError, Equatable {
    case owedMissing, disbursedMissing, moreThanSanctioned, rateMissing, rateTooHigh, emiMissing, dayMissing, tenureMissing, accountMissing, lastTooEarly, historyWrong

    public var errorDescription: String? {
        switch self {
        case .owedMissing: "Enter what you owe now, as your bank shows it."
        case .disbursedMissing: "Enter how much the bank has paid out."
        case .moreThanSanctioned: "The bank can't have paid out more than the loan it agreed to."
        case .rateMissing: "Enter the interest rate."
        case .rateTooHigh: "The interest rate can't be above \(Loan.highestRate / 100)% a year."
        case .emiMissing: "Enter the EMI."
        case .dayMissing: "Choose the day of the month the EMI is paid."
        case .tenureMissing: "Enter how many months are left."
        case .accountMissing: "Choose the account that pays."
        case .lastTooEarly: "The last payment can't be before the next one."
        case .historyWrong: "The history of this loan can't be right."
        }
    }
}

// MARK: - Interest

/// A loan as days go by. Interest is worked out on what is owed at the end of each day, and added on the last day of the month, in whole rupees like banks do.
struct LoanRun {
    /// Everything up to the end of this day is in.
    private(set) var day: Day
    /// As the bank shows it, so without the interest of this month so far.
    private(set) var owed: Money
    /// All interest added since the start.
    private(set) var interest = Money.zero
    /// Interest of an earlier month that the bank hasn't added yet.
    private var late: Money
    /// The interest of this month so far, in parts too small for a paisa. A number this large can't overflow.
    private var building: Int128
    private let rates: [LoanRate]

    private static let parts = Int128(10_000 * 365)

    /// `building` is that of this month up to the end of `day`.
    init(on day: Day, owed: Money, late: Money = .zero, building: Int128, rates: [LoanRate]) {
        (self.day, self.owed, self.late, self.building, self.rates) = (day, owed, late, building, rates)
        // The month ends with this day, but the figure of the bank is from before it did.
        if day == day.inMonth.lastDay { (self.late, self.building) = (late + Self.rounded(building), 0) }
    }

    /// The interest of some days on the same amount.
    static func interest(on owed: Money, rate: Int, days: Int) -> Int128 { Int128(max(owed.paise, 0)) * Int128(rate) * Int128(days) }

    static func rounded(_ interest: Int128) -> Money { Money(rupees: Int64(clamping: (2 * interest + 100 * parts) / (200 * parts))) }

    private func rate(on day: Day) -> Int { (rates.last { $0.from <= day } ?? rates.first)?.hundredths ?? 0 }

    /// What would pay it off today.
    var toClose: Money { owed + late + Self.rounded(building) }

    mutating func pass(through last: Day) {
        while day < last {
            addLate()
            let first = day.adding(days: 1), monthEnd = first.inMonth.lastDay
            let change = rates.first { $0.from > first }?.from.adding(days: -1)
            let end = min(last, monthEnd, change ?? last)
            building += Self.interest(on: owed, rate: rate(on: first), days: first.days(until: end) + 1)
            day = end
            if end == monthEnd {
                add(Self.rounded(building))
                building = 0
            }
        }
    }

    private mutating func add(_ amount: Money) {
        owed += amount
        interest += amount
    }

    /// Adds the interest of an earlier month now, and not on the next day.
    mutating func addLate() {
        add(late)
        late = .zero
    }

    /// Something that happens on the day after `day`: a payment when it is negative, or else something that is owed on top, such as a fee.
    mutating func take(_ change: Money) {
        let rest = toClose
        // This pays it off, so the bank asks for the interest up to here at once.
        if rest > .zero, rest + change <= .zero {
            interest += rest - owed
            (owed, late, building) = (rest, .zero, 0)
        }
        owed += change
    }
}

extension Ledger {
    public func loan(_ id: UUID?) -> Loan? { id.flatMap { loansByID[$0] } }

    /// What is owed on a loan now. Nil when it was never confirmed.
    public func owed(on loanID: UUID, _ day: Day) -> Money? { balance(of: loanID, on: day).map { -$0 } }

    /// Whether the interest of the month that ends, or has just ended, is in what the app says is owed on `day`. Only asked around the end of a month.
    public func figureHasInterest(_ loanID: UUID, on day: Day) -> Bool {
        // From an older figure the app has added it. One of the same day stays as it was confirmed.
        guard let figure = latest[.account(loanID)], figure.day == day else { return true }
        let answer = loan(loanID)?.interestAnswer.flatMap { $0.checkpointID == figure.id ? $0.isIncluded : nil }
        return answer ?? Loan.usuallyHasInterest(on: day)
    }

    /// The loan at the end of a day, going from the figure the user confirmed last. Nil without one, or for a day before it.
    func run(of loan: Loan, through day: Day, adding more: [LedgerEntry] = []) -> LoanRun? {
        guard let figure = latest[.account(loan.id)], figure.day <= day else { return nil }
        let changes = changes(since: figure, of: loan.id, adding: more).filter { $0.day <= day }
        var run = start(of: loan, figure, changedThatDay: changes.filter { $0.day == figure.day }.map(\.amount).sum())
        for next in changes {
            run.pass(through: next.day.adding(days: -1))
            run.take(next.amount)
        }
        run.pass(through: day)
        return run
    }

    /// The loan on the day its figure was confirmed. That month's interest began before it, on what was owed then.
    private func start(of loan: Loan, _ figure: Checkpoint, changedThatDay: Money) -> LoanRun {
        let owed = -figure.amount, month = figure.day.inMonth
        let isIn = loan.interestAnswer.flatMap { $0.checkpointID == figure.id ? $0.isIncluded : nil }
        // Payments that are in the figure already. Before each of them, more was owed.
        let paid = activity.compactMap { entry -> (day: Day, amount: Money)? in
            guard entry.uses(loan.id), entry.day <= figure.day, entry.day >= month.previous.firstDay else { return nil }
            return (entry.day, change(by: entry, to: loan.id, isIncluded: true))
        }
        /// The interest from the first of a month until the day before `end`.
        func interest(from first: Day, until end: Day, plus late: Money) -> Int128 {
            var total: Int128 = 0, day = first
            while day < end {
                total += LoanRun.interest(on: owed + late - paid.filter { $0.day > day }.map(\.amount).sum(), rate: loan.rate(on: day), days: 1)
                day = day.adding(days: 1)
            }
            return total
        }
        let late = figure.day.day <= 3 && isIn == false ? LoanRun.rounded(interest(from: month.previous.firstDay, until: month.firstDay, plus: .zero)) : .zero
        let building = interest(from: month.firstDay, until: figure.day, plus: late) + LoanRun.interest(on: owed + late + changedThatDay, rate: loan.rate(on: figure.day), days: 1)
        return LoanRun(on: figure.day, owed: owed, late: late, building: figure.day == month.lastDay && isIn == true ? 0 : building, rates: loan.rates)
    }

    /// Cuts payments to what is still owed on their loan, and leaves out those after it is paid off. Only for loans with details and a figure.
    func capped(_ coming: [LedgerEntry]) -> [LedgerEntry] {
        guard coming.contains(where: { loan($0.toAccountID) != nil }) else { return coming }
        var amounts: [UUID: Money] = [:], earlier: [LedgerEntry] = []
        // In the order they happen, because each one changes what is owed for the next. Also those that take money from a loan.
        for var entry in coming.sorted(by: { ($0.day, $0.createdAt, $0.id) < ($1.day, $1.createdAt, $1.id) }) where loan(entry.accountID) != nil || loan(entry.toAccountID) != nil {
            if let loan = loan(entry.toAccountID), !isIncluded(entry, .to), let run = run(of: loan, onTheWayTo: entry.day, adding: earlier) {
                let amount = min(entry.amount, max(run.toClose, .zero))
                if amount != entry.amount { amounts[entry.id] = amount }
                entry.amount = amount
            }
            earlier.append(entry)
        }
        return coming.compactMap { entry in
            guard let amount = amounts[entry.id] else { return entry }
            guard amount > .zero else { return nil }
            var entry = entry
            entry.amount = amount
            return entry
        }
    }

    /// The loan with the payments of `day` so far, but before the interest of that day.
    private func run(of loan: Loan, onTheWayTo day: Day, adding more: [LedgerEntry]) -> LoanRun? {
        guard let figure = latest[.account(loan.id)], var run = run(of: loan, through: day.adding(days: -1), adding: more) else { return nil }
        for next in changes(since: figure, of: loan.id, adding: more) where next.day == day { run.take(next.amount) }
        return run
    }

    /// What changed the amount owed on a loan since this figure, the earliest first. A payment is negative.
    private func changes(since figure: Checkpoint, of loanID: UUID, adding more: [LedgerEntry]) -> [(day: Day, amount: Money)] {
        (activity + more).compactMap { entry in
            guard entry.uses(loanID) else { return nil }
            let amount = change(by: entry, to: loanID, isIncluded: false)
            // One the bank hadn't processed yet counts from the day of the figure.
            return amount == .zero ? nil : (max(entry.day, figure.day), amount)
        }
        .sorted { $0.day < $1.day }
    }

    /// What an entry does to the amount owed, if it is in the confirmed figure already, or if it isn't.
    private func change(by entry: LedgerEntry, to loanID: UUID, isIncluded: Bool) -> Money {
        [LedgerEntry.Side.from, .to].filter { ($0 == .from ? entry.accountID : entry.toAccountID) == loanID && self.isIncluded(entry, $0) == isIncluded }
            .map { -Self.moneyIn(entry, $0) }.sum()
    }
}
