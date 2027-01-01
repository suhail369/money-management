import Foundation

/// A line of a loan's past, as on the statement of the bank. It belongs to the loan and isn't an entry, so it never counts as spending.
public struct LoanLine: Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        /// Money the bank gave.
        case paidOut
        case payment, interest
        /// A fee, or an insurance the bank put on the loan.
        case charge
    }

    public var day: Day
    public var kind: Kind
    public var amount: Money
    /// It isn't from a statement, but follows from what is known.
    public var isWorkedOut: Bool

    public init(day: Day, kind: Kind, amount: Money, isWorkedOut: Bool = false) { (self.day, self.kind, self.amount, self.isWorkedOut) = (day, kind, amount, isWorkedOut) }

    /// What it does to the amount owed.
    var change: Money { kind == .payment ? -amount : amount }
}

/// One thing that happened to a loan.
public struct LoanStep: Identifiable, Hashable, Sendable {
    public enum What: Hashable, Sendable {
        case line(LoanLine.Kind, Money)
        /// In hundredths of a percent.
        case rate(Int, before: Int)
        /// The bank showed another figure than the app. Below zero when it was less.
        case corrected(Money)
    }

    public let id: Int
    public let day: Day
    public let what: What
    /// What was owed after it.
    public let owed: Money
    public let isWorkedOut: Bool
}

public struct LoanTotals: Hashable, Sendable {
    public var paidOut: Money, paid: Money, interest: Money, charges: Money
    /// How far the figures of the bank were from those of the app.
    public var corrected: Money

    public init(paidOut: Money = .zero, paid: Money = .zero, interest: Money = .zero, charges: Money = .zero, corrected: Money = .zero) {
        (self.paidOut, self.paid, self.interest, self.charges, self.corrected) = (paidOut, paid, interest, charges, corrected)
    }

    /// What the payments took off the loan itself. Below zero when interest and charges were more.
    public var principal: Money { paid - interest - charges }

    init(_ steps: some Sequence<LoanStep>) {
        self.init()
        for step in steps {
            switch step.what {
            case .line(.paidOut, let amount): paidOut += amount
            case .line(.payment, let amount): paid += amount
            case .line(.interest, let amount): interest += amount
            case .line(.charge, let amount): charges += amount
            case .corrected(let amount): corrected += amount
            case .rate: break
            }
        }
    }
}

/// A loan from its first day until now.
public struct LoanPast: Hashable, Sendable {
    /// A financial year, from April to March.
    public struct Year: Identifiable, Hashable, Sendable {
        public let startYear: Int
        public let steps: [LoanStep]
        public let totals: LoanTotals
        public let owedAtEnd: Money
        public var id: Int { startYear }
        public var title: String { LoanYear.title(startYear) }
    }

    /// The earliest first, like the years.
    public let steps: [LoanStep]
    public let years: [Year]
    public let totals: LoanTotals
    public var since: Day { steps[0].day }

    /// Nil without a step.
    init?(_ steps: [LoanStep]) {
        guard !steps.isEmpty else { return nil }
        self.steps = steps
        totals = LoanTotals(steps)
        years = Dictionary(grouping: steps) { LoanYear.startYear(of: $0.day) }.sorted { $0.key < $1.key }.map { Year(startYear: $0, steps: $1, totals: LoanTotals($1), owedAtEnd: $1.last!.owed) }
    }
}

extension Ledger {
    /// Everything that happened to a loan until `today`: its history from the bank, and after that its payments and the interest the app works out.
    /// Nil without that history, because then the beginning isn't known.
    public func past(of loanID: UUID, on today: Day) -> LoanPast? {
        guard let loan = loansByID[loanID], let last = loan.history.last else { return nil }
        var steps: [LoanStep] = [], rates = zip(loan.rates, loan.rates.dropFirst()).filter { $1.from > loan.history[0].day && $1.from <= today }.map { (before: $0.hundredths, rate: $1) }
        func add(_ what: LoanStep.What, on day: Day, owed: Money, isWorkedOut: Bool = false) {
            // A new rate counts from the beginning of its day.
            while let next = rates.first, next.rate.from <= day { addRate(next.rate, before: next.before) }
            steps.append(LoanStep(id: steps.count, day: day, what: what, owed: owed, isWorkedOut: isWorkedOut))
        }
        func addRate(_ rate: LoanRate, before: Int) {
            rates.removeFirst()
            steps.append(LoanStep(id: steps.count, day: rate.from, what: .rate(rate.hundredths, before: before), owed: steps.last?.owed ?? .zero, isWorkedOut: false))
        }

        var owed = Money.zero
        for line in loan.history {
            owed += line.change
            add(.line(line.kind, line.amount), on: line.day, owed: owed, isWorkedOut: line.isWorkedOut)
        }

        // It goes on from the last line, a day with something at a time.
        var run = LoanRun(on: last.day, owed: owed, building: loan.buildingAfterHistory, rates: loan.rates)
        /// Lets days go by, and adds the interest of each month.
        func pass(through day: Day) {
            while run.day < day {
                let before = run.interest
                // The next day alone, because it can have interest of the month before.
                run.pass(through: run.day == last.day ? min(run.day.adding(days: 1), day) : min(run.day.adding(days: 1).inMonth.lastDay, day))
                if run.interest > before { add(.line(.interest, run.interest - before), on: run.day, owed: run.owed, isWorkedOut: true) }
            }
        }
        let changes = activity.filter { $0.uses(loanID) && $0.day > last.day && $0.day <= today }.sorted { ($0.day, $0.createdAt, $0.id) < ($1.day, $1.createdAt, $1.id) }
        let figures = Dictionary(grouping: checkpoints.filter { $0.target == .account(loanID) && $0.day > last.day && $0.day <= today }, by: \.day)
        for day in Set(changes.map(\.day)).union(figures.keys).sorted() {
            pass(through: day.adding(days: -1))
            for entry in changes where entry.day == day {
                let amount = [LedgerEntry.Side.from, .to].filter { ($0 == .from ? entry.accountID : entry.toAccountID) == loanID }.map { -Self.moneyIn(entry, $0) }.sum()
                guard amount != .zero else { continue }
                let before = run.interest, owed = run.owed
                run.take(amount)
                // Paying it off also pays the interest up to that day.
                if run.interest > before { add(.line(.interest, run.interest - before), on: day, owed: owed + run.interest - before, isWorkedOut: true) }
                add(.line(amount.isNegative ? .payment : .paidOut, amount.isNegative ? -amount : amount), on: day, owed: run.owed)
            }
            guard figures[day] != nil else { continue }
            pass(through: day)
            // What the app said on that day, going from the figure. Interest the bank hadn't added yet is no difference.
            let then = Ledger(accounts: accounts, entries: entries.filter { $0.uses(loanID) }, checkpoints: checkpoints.filter { $0.target == .account(loanID) && $0.day <= day }, loans: [loan])
            guard var real = then.run(of: loan, through: day) else { continue }
            real.addLate()
            if real.owed != run.owed { add(.corrected(real.owed - run.owed), on: day, owed: real.owed) }
            run = real
        }
        pass(through: today)
        while let next = rates.first { addRate(next.rate, before: next.before) }
        return LoanPast(steps)
    }
}

extension Loan {
    /// The interest of the month in which the history ends, up to its last line, in the parts `LoanRun` works with. Zero when it was added already.
    fileprivate var buildingAfterHistory: Int128 {
        guard let last = history.last, history.last(where: { $0.kind == .interest })?.day != last.day.inMonth.lastDay else { return 0 }
        let first = max(last.day.inMonth.firstDay, history[0].day)
        var day = first, total: Int128 = 0
        while day <= last.day {
            total += LoanRun.interest(on: history.prefix { $0.day <= day }.map(\.change).sum(), rate: rate(on: day), days: 1)
            day = day.adding(days: 1)
        }
        return total
    }
}
