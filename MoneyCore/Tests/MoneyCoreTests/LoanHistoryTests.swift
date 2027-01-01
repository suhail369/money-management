import Foundation
import Testing
@testable import MoneyCore

private typealias S = LoanSample

/// An invented loan from its first day: ₹10,00,000 paid out on 15 December 2026 at 8.50%, and ₹2,00,000 more on 10 January 2027 at 9%.
@Suite struct LoanHistoryTests {
    private static let lines = [
        LoanLine(day: Day(2026, 12, 15), kind: .charge, amount: Money(rupees: 1_000)),
        LoanLine(day: Day(2026, 12, 15), kind: .paidOut, amount: Money(rupees: 1_000_000)),
        LoanLine(day: Day(2026, 12, 20), kind: .payment, amount: Money(rupees: 1_000)),
        LoanLine(day: Day(2026, 12, 31), kind: .interest, amount: Money(rupees: 3_960)),
        LoanLine(day: Day(2027, 1, 5), kind: .payment, amount: Money(rupees: 25_000)),
        LoanLine(day: Day(2027, 1, 10), kind: .paidOut, amount: Money(rupees: 200_000)),
        LoanLine(day: Day(2027, 1, 31), kind: .interest, amount: Money(rupees: 8_309)),
    ]
    private static var loan: Loan {
        var loan = S.loan
        loan.rates = [LoanRate(from: Day(2026, 12, 15), hundredths: 850), LoanRate(from: Day(2027, 1, 20), hundredths: 900)]
        loan.history = lines
        return loan
    }
    private static let owed: Int64 = 1_187_269

    @Test func itShowsWhatWasOwedAfterEachStep() throws {
        let past = try #require(S.ledger([], [], loan: Self.loan).past(of: S.home, on: Day(2027, 1, 31)))
        #expect(past.steps.map(\.owed) == [1_000, 1_001_000, 1_000_000, 1_003_960, 978_960, 1_178_960, 1_178_960, 1_187_269].map { Money(rupees: $0) })
        #expect(past.steps[6].what == .rate(900, before: 850) && past.steps[6].day == Day(2027, 1, 20))
        #expect(past.steps.map(\.id) == Array(0..<8))
        #expect(past.since == Day(2026, 12, 15))
    }

    @Test func itAddsUpAllOfItAndEachYear() throws {
        let past = try #require(S.ledger([S.payment(25_000, on: Day(2027, 4, 5))], [], loan: Self.loan).past(of: S.home, on: Day(2027, 4, 10)))
        #expect(past.years.map(\.title) == ["2026–27", "2027–28"])
        let first = past.years[0], last = past.years[1]
        #expect(first.totals.paidOut == Money(rupees: 1_200_000) && first.totals.paid == Money(rupees: 26_000) && first.totals.charges == Money(rupees: 1_000))
        // ₹3,960 and ₹8,309 from the bank, and February and March worked out: 11,87,269 × 9% × 28 ÷ 365 = 8,197 and 11,95,466 × 9% × 31 ÷ 365 = 9,138.
        #expect(first.totals.interest == Money(rupees: 3_960 + 8_309 + 8_197 + 9_138))
        #expect(first.owedAtEnd == Money(rupees: 1_204_604) && last.owedAtEnd == Money(rupees: 1_179_604))
        #expect(last.totals == LoanTotals(paid: Money(rupees: 25_000)))
        #expect(past.totals.paid == Money(rupees: 51_000) && past.totals.interest == first.totals.interest)
        // What the payments took off, after interest and charges.
        #expect(first.totals.principal == Money(rupees: 26_000 - 29_604 - 1_000))
    }

    @Test func itGoesOnWithPaymentsAndInterest() throws {
        let ledger = S.ledger([S.payment(25_000, on: Day(2027, 2, 5))], [S.figure(Self.owed, on: Day(2027, 2, 1))], loan: Self.loan), today = Day(2027, 3, 2)
        let past = try #require(ledger.past(of: S.home, on: today)), new = past.steps.dropFirst(8)
        #expect(new.map(\.day) == [Day(2027, 2, 5), Day(2027, 2, 28)])
        #expect(new.first?.what == .line(.payment, Money(rupees: 25_000)))
        // The interest isn't from the bank.
        #expect(new.map(\.isWorkedOut) == [false, true] && !past.steps.prefix(8).contains(where: \.isWorkedOut))
        #expect(past.steps.last?.owed == ledger.owed(on: S.home, today))
    }

    @Test func anotherFigureFromTheBankIsACorrection() throws {
        let figures = [S.figure(Self.owed, on: Day(2027, 2, 1)), S.figure(1_150_000, on: Day(2027, 2, 15))], ledger = S.ledger([], figures, loan: Self.loan), today = Day(2027, 3, 20)
        let past = try #require(ledger.past(of: S.home, on: today)), new = past.steps.dropFirst(8)
        #expect(new.first?.day == Day(2027, 2, 15) && new.first?.what == .corrected(Money(rupees: 1_150_000 - Self.owed)) && new.first?.owed == Money(rupees: 1_150_000))
        #expect(new.count == 2 && past.steps.last?.owed == ledger.owed(on: S.home, today))
        // So the totals still explain what is owed.
        #expect(past.totals.corrected == Money(rupees: 1_150_000 - Self.owed))
        #expect(past.totals.paidOut - past.totals.principal + past.totals.corrected == past.steps.last?.owed)
    }

    /// Around the end of a month the bank may not have added the interest yet. That is no correction.
    @Test(arguments: [Day(2027, 2, 28), Day(2027, 3, 1)]) func aFigureWithoutTheInterestYetIsNoCorrection(_ day: Day) throws {
        var loan = Self.loan
        let figure = S.figure(Self.owed, on: day)
        loan.interestAnswer = InclusionChoice(checkpointID: figure.id, isIncluded: false)
        let ledger = S.ledger([], [figure], loan: loan), past = try #require(ledger.past(of: S.home, on: Day(2027, 3, 5))), new = past.steps.dropFirst(8)
        #expect(new.map(\.what) == [.line(.interest, Money(rupees: 8_197))] && new.first?.day == Day(2027, 2, 28))
        #expect(past.steps.last?.owed == ledger.owed(on: S.home, Day(2027, 3, 5)))
    }

    /// The interest up to that day is still to come.
    @Test func aHistoryThatEndsInTheMiddleOfAMonthGoesOn() throws {
        var loan = Self.loan
        loan.history = Array(Self.lines.dropLast())
        let past = try #require(S.ledger([], [], loan: loan).past(of: S.home, on: Day(2027, 2, 3)))
        #expect(past.steps.last?.what == .line(.interest, Money(rupees: 8_309)) && past.steps.last?.day == Day(2027, 1, 31))
        loan.history = Array(Self.lines.prefix(3))
        #expect(S.ledger([], [], loan: loan).past(of: S.home, on: Day(2027, 1, 2))?.steps.last?.what == .line(.interest, Money(rupees: 3_960)))
    }

    @Test func itEndsWhenTheLoanIsPaidOff() throws {
        let ledger = S.ledger([S.payment(1_187_269 + 1_757, on: Day(2027, 2, 7))], [S.figure(Self.owed, on: Day(2027, 2, 1))], loan: Self.loan)
        let past = try #require(ledger.past(of: S.home, on: Day(2027, 5, 1)))
        #expect(past.steps.dropFirst(8).map(\.what) == [.line(.interest, Money(rupees: 1_757)), .line(.payment, Money(rupees: 1_189_026))])
        #expect(past.steps.last?.owed == .zero)
    }

    /// Lines that are not from a statement say so.
    @Test func whatWasWorkedOutIsMarked() {
        var loan = Self.loan
        loan.history[4].isWorkedOut = true
        #expect(S.ledger([], [], loan: loan).past(of: S.home, on: Day(2027, 1, 31))?.steps.filter(\.isWorkedOut).map(\.day) == [Day(2027, 1, 5)])
    }

    @Test func aLoanWithoutOneHasNone() {
        #expect(S.ledger().past(of: S.home, on: S.start) == nil)
        #expect(S.ledger(loan: Self.loan).past(of: S.car, on: S.start) == nil)
    }

    /// It is the past. What is owed now comes from the confirmed figure alone.
    @Test func itChangesNothingAboutTheLoanNow() {
        let day = Day(2027, 6, 1), with = S.ledger([S.payment(25_000, on: Day(2027, 2, 5))], [S.figure(Self.owed, on: Day(2027, 2, 1))], repeats: [S.emi], loan: Self.loan)
        var loan = Self.loan
        loan.history = []
        let without = S.ledger(Array(with.entries), Array(with.checkpoints), repeats: with.repeats, loan: loan)
        #expect(with.owed(on: S.home, day) == without.owed(on: S.home, day) && with.future(of: S.home, on: day) == without.future(of: S.home, on: day))
    }

    @Test func linesHaveToBeInOrderAndHaveAnAmount() throws {
        #expect(try Self.loan.checked() == Self.loan)
        var loan = Self.loan
        loan.history.swapAt(0, 4)
        #expect(throws: LoanProblem.historyWrong) { try loan.checked() }
        loan.history = [LoanLine(day: S.start, kind: .payment, amount: .zero)]
        #expect(throws: LoanProblem.historyWrong) { try loan.checked() }
    }
}
