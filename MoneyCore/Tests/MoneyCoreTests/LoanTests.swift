import Foundation
import Testing
@testable import MoneyCore

/// An invented loan: ₹24,00,000 owed on 1 January 2027 at 8.50%, with ₹25,000 on the 5th of each month.
/// The expected figures come from a separate calculation that goes day by day.
enum LoanSample {
    static let home = UUID(), car = UUID()
    static let start = Day(2027, 1, 1)
    static let loan = Loan(id: home, sanctioned: Money(rupees: 3_000_000), disbursed: Money(rupees: 2_800_000), rates: [LoanRate(from: Day(2023, 1, 1), hundredths: 850)],
                           emi: Money(rupees: 25_000), emiDay: 5)
    static let accounts = Sample.accounts + [Account(id: home, name: "Flat loan", group: .loan), Account(id: car, name: "Car loan", group: .loan)]

    static func at(_ day: Day, hour: Int = 10) -> Date { day.date().addingTimeInterval(Double(hour - 12) * 3600) }

    static func figure(_ rupees: Int64, on day: Day = start, of account: UUID = home, hour: Int = 10) -> Checkpoint {
        Checkpoint(target: .account(account), day: day, at: at(day, hour: hour), amount: Money(rupees: -rupees))
    }

    static func payment(_ rupees: Int64, on day: Day, to account: UUID = home, hour: Int = 11) -> LedgerEntry {
        LedgerEntry(kind: .expense, day: day, createdAt: at(day, hour: hour), amount: Money(rupees: rupees), accountID: Sample.bank, toAccountID: account)
    }

    static func rule(_ rupees: Int64, _ frequency: Frequency, from day: Day, id: UUID = UUID(), to account: UUID = home) -> RepeatRule {
        RepeatRule(id: id, createdAt: at(start), entry: EntryTemplate(kind: .expense, amount: Money(rupees: rupees), accountID: Sample.bank, toAccountID: account), frequency: frequency,
                   start: day, doneThrough: day.adding(days: -1))
    }

    /// The EMI as a payment that adds itself, like the one the app makes.
    static var emi: RepeatRule { rule(25_000, .monthly, from: Day(2027, 1, 5), id: loan.emiRuleID) }
    static var weekly: RepeatRule { rule(1_500, .weekly, from: Day(2027, 1, 4)) }

    static func ledger(_ entries: [LedgerEntry] = [], _ figures: [Checkpoint] = [figure(2_400_000)], repeats: [RepeatRule] = [], loan: Loan = loan) -> Ledger {
        Ledger(accounts: accounts, entries: entries, checkpoints: figures, repeats: repeats, loans: [loan])
    }
}

private typealias S = LoanSample

@Suite struct LoanPaymentTests {
    @Test func aPaymentIsSpentOnceAndLowersBothAccounts() {
        let bank = Checkpoint(target: .account(Sample.bank), day: S.start, at: S.at(S.start), amount: Money(rupees: 60_000)), pay = S.payment(25_000, on: Day(2027, 1, 5))
        let ledger = S.ledger([pay], [S.figure(2_400_000), bank])
        #expect(pay.spent == Money(rupees: 25_000))
        #expect(ledger.balance(of: Sample.bank, on: Day(2027, 1, 5)) == Money(rupees: 35_000))
        #expect(ledger.balance(of: S.home, on: Day(2027, 1, 5)) == Money(rupees: -2_375_000))
    }

    @Test func itAlsoLowersALoanWithoutDetails() {
        let ledger = Ledger(accounts: S.accounts, entries: [S.payment(5_000, on: Day(2027, 2, 5), to: S.car)], checkpoints: [S.figure(90_000, of: S.car)])
        #expect(ledger.balance(of: S.car, on: Day(2027, 2, 28)) == Money(rupees: -85_000))
    }

    @Test func oneInTheFigureAlreadyChangesNothing() {
        var pay = S.payment(25_000, on: S.start, hour: 12)
        let figure = S.figure(2_400_000)
        #expect(S.ledger([pay], [figure]).needsInclusionAnswer(pay, side: .to))
        pay.toChoice = InclusionChoice(checkpointID: figure.id, isIncluded: true)
        #expect(S.ledger([pay], [figure]).balance(of: S.home, on: S.start) == Money(rupees: -2_400_000))
    }
}

@Suite struct LoanAroundTheAppTests {
    private let pay = S.payment(25_000, on: Day(2027, 1, 5))

    /// The loan goes, but the money was spent all the same.
    @Test(arguments: [AccountRemoval.withEntries, .movingEntries(to: S.car), .movingEntries(to: Sample.savings)]) func aPaymentOutlivesItsLoan(_ removal: AccountRemoval) {
        let after = S.ledger([pay], repeats: [S.emi, S.weekly]).removing(S.home, removal)
        #expect(after.entries.map(\.spent) == [Money(rupees: 25_000)])
        #expect(after.entries.first?.toAccountID == nil)
        #expect(after.entries.first?.accountID == Sample.bank)
        #expect(after.loans.isEmpty && after.repeats.isEmpty)
    }

    /// Payments stay and repeating ones stop, whatever the user answers. So deleting the loan asks nothing about them.
    @Test func paymentsAreNothingToAskAboutWhenALoanGoes() {
        let ledger = S.ledger([pay, S.payment(1_000, on: Day(2027, 1, 9))], repeats: [S.emi, S.weekly])
        let loan = ledger.contents(of: S.home), bank = ledger.contents(of: Sample.bank)
        #expect(loan.isEmpty && loan.days == nil)
        #expect(loan.loanPayments == 2 && loan.loanRepeats == 2)
        #expect(bank.entries == 2 && bank.repeats == 2 && bank.loanPayments == 0 && bank.loanRepeats == 0)
    }

    @Test func itGoesWithTheAccountThatPaid() {
        let ledger = S.ledger([pay], repeats: [S.emi])
        #expect(ledger.removing(Sample.bank, .withEntries).entries.isEmpty)
        let moved = ledger.removing(Sample.bank, .movingEntries(to: Sample.savings))
        #expect(moved.entries.first?.accountID == Sample.savings && moved.entries.first?.toAccountID == S.home)
        #expect(moved.repeats.first?.entry.accountID == Sample.savings && moved.loans == [S.loan])
        // From the loan to itself is nothing.
        #expect(ledger.removing(Sample.bank, .movingEntries(to: S.home)).entries.isEmpty)
    }

    @Test func aStarOfAPaymentGoesWithTheLoan() {
        let star = Star(id: UUID(), addedAt: S.at(S.start), entry: EntryTemplate(pay))
        #expect(star.moved(from: S.home, to: Sample.savings) == nil)
        #expect(star.moved(from: Sample.bank, to: Sample.savings)?.entry.toAccountID == S.home)
    }

    @Test func itNeverBreaksAStreakAndIsNoIdeaToSave() {
        let fun = MoneyCategory(name: "Fun"), tree = CategoryTree([fun])
        let payments = (1...12).map { month in
            var pay = S.payment(5_000, on: Day(2026, month, 5))
            (pay.categoryID, pay.note) = (fun.id, "Loan")
            return pay
        }
        let ledger = S.ledger(payments)
        #expect(StreakReport(ledger: ledger, categories: tree, answers: [Day(2026, 12, 5)], today: Day(2026, 12, 5)).state(of: Day(2026, 12, 5)) == .noSpend)
        #expect(MonthSummary(ledger: ledger, categories: tree, month: Month(2026, 12), today: Day(2027, 1, 1)).ideas.isEmpty)
    }

    @Test func itHasItsOwnPartOfHome() {
        #expect(S.ledger().homeCards(.loans).map(\.accountIDs) == [[S.home]])
        // One without details stays with the other accounts.
        #expect(S.ledger().homeCards(.others).flatMap(\.accountIDs).contains(S.car))
        #expect(!S.ledger().homeCards(.others).flatMap(\.accountIDs).contains(S.home))
    }
}

@Suite struct LoanInterestTests {
    @Test func whatIsPaidTooMuchIsShown() {
        // 10 days of interest: 1,00,000 × 8.5% × 10 ÷ 365 = 232.88, so 233 in whole rupees.
        let ledger = S.ledger([S.payment(101_000, on: Day(2027, 1, 11))], [S.figure(100_000)])
        #expect(ledger.balance(of: S.home, on: Day(2027, 1, 11)) == Money(rupees: 767))
        #expect(ledger.balance(of: S.home, on: Day(2027, 3, 31)) == Money(rupees: 767))
        #expect(ledger.future(of: S.home, on: Day(2027, 1, 11)) == .paidOff)
    }

    /// 31 days on the same balance: 24,00,000 × 8.5% × 31 ÷ 365.
    @Test func itIsAddedOnTheLastDayOfTheMonth() {
        let ledger = S.ledger()
        #expect(ledger.balance(of: S.home, on: Day(2027, 1, 30)) == Money(rupees: -2_400_000))
        #expect(ledger.balance(of: S.home, on: Day(2027, 1, 31)) == Money(rupees: -2_417_326))
        #expect(ledger.balance(of: S.home, on: Day(2027, 2, 27)) == Money(rupees: -2_417_326))
    }

    @Test func aFigureSetInTheMiddleOfAMonthGetsTheWholeMonth() {
        // The EMI of the 5th is in the figure, so 25,000 more was owed until the 4th.
        let emi = S.payment(25_000, on: Day(2027, 1, 5)), figure = S.figure(2_400_000, on: Day(2027, 1, 20))
        #expect(S.ledger([emi], [figure]).balance(of: S.home, on: Day(2027, 1, 20)) == Money(rupees: -2_400_000))
        #expect(S.ledger([emi], [figure]).balance(of: S.home, on: Day(2027, 1, 31)) == Money(rupees: -2_417_349))
        let extra = S.payment(10_000, on: Day(2027, 1, 25))
        #expect(S.ledger([emi, extra], [figure]).balance(of: S.home, on: Day(2027, 1, 31)) == Money(rupees: -2_407_333))
    }

    @Test func aFigureOfTheLastDayWaitsForTheInterestOfThatNight() {
        let figure = S.figure(2_400_000, on: Day(2027, 1, 31)), ledger = S.ledger([], [figure])
        #expect(ledger.balance(of: S.home, on: Day(2027, 1, 31)) == Money(rupees: -2_400_000))
        #expect(ledger.balance(of: S.home, on: Day(2027, 2, 1)) == Money(rupees: -2_417_326))

        var loan = S.loan
        loan.interestAnswer = InclusionChoice(checkpointID: figure.id, isIncluded: true)
        #expect(S.ledger([], [figure], loan: loan).balance(of: S.home, on: Day(2027, 2, 1)) == Money(rupees: -2_400_000))
    }

    @Test func onTheFirstDaysTheInterestOfLastMonthCanStillBeMissing() {
        let figure = S.figure(2_400_000, on: Day(2027, 2, 2))
        #expect(S.ledger([], [figure]).balance(of: S.home, on: Day(2027, 2, 3)) == Money(rupees: -2_400_000))
        var loan = S.loan
        loan.interestAnswer = InclusionChoice(checkpointID: figure.id, isIncluded: false)
        #expect(S.ledger([], [figure], loan: loan).balance(of: S.home, on: Day(2027, 2, 2)) == Money(rupees: -2_400_000))
        #expect(S.ledger([], [figure], loan: loan).balance(of: S.home, on: Day(2027, 2, 3)) == Money(rupees: -2_417_326))
    }

    @Test func anAnswerForAnOlderFigureIsForgotten() {
        let old = S.figure(2_500_000, on: Day(2026, 12, 31)), new = S.figure(2_400_000, on: Day(2027, 1, 31))
        var loan = S.loan
        loan.interestAnswer = InclusionChoice(checkpointID: old.id, isIncluded: true)
        #expect(S.ledger([], [old, new], loan: loan).balance(of: S.home, on: Day(2027, 2, 1)) == Money(rupees: -2_417_326))
    }

    /// The app's own figure can be confirmed with one tap, so it has to know whether the interest is in it.
    @Test func theAppKnowsWhetherItsOwnFigureHasTheInterest() {
        let lastDay = Day(2027, 1, 31), second = Day(2027, 2, 2)
        func has(_ figure: Checkpoint, _ answer: Bool?, on day: Day) -> Bool {
            var loan = S.loan
            loan.interestAnswer = answer.map { InclusionChoice(checkpointID: figure.id, isIncluded: $0) }
            return S.ledger([], [figure], loan: loan).figureHasInterest(S.home, on: day)
        }
        // From an older figure, the app has added it.
        #expect(has(S.figure(2_400_000), nil, on: lastDay))
        #expect(has(S.figure(2_400_000), nil, on: second))
        // A figure of the same day stays as it was confirmed.
        #expect(!has(S.figure(2_400_000, on: lastDay), nil, on: lastDay))
        #expect(has(S.figure(2_400_000, on: lastDay), true, on: lastDay))
        #expect(has(S.figure(2_400_000, on: second), nil, on: second))
        #expect(!has(S.figure(2_400_000, on: second), false, on: second))
        // A day later it was added.
        #expect(has(S.figure(2_400_000, on: lastDay), false, on: Day(2027, 2, 1)))
    }

    /// The bank counts down by itself too.
    @Test func theTenureAtTheBankGetsShorter() {
        var loan = S.loan
        #expect(loan.bankMonthsLeft(on: S.start) == nil)
        (loan.bankMonths, loan.bankMonthsOn) = (200, Day(2027, 1, 20))
        #expect(loan.bankMonthsLeft(on: Day(2027, 1, 31)) == 200)
        #expect(loan.bankMonthsLeft(on: Day(2027, 3, 1)) == 198)
        #expect(loan.bankMonthsLeft(on: Day(2060, 3, 1)) == 0)
    }

    @Test func onlyAFewDaysNeedTheQuestion() {
        #expect([Day(2027, 1, 31), Day(2027, 2, 28), Day(2027, 2, 1), Day(2027, 2, 3)].allSatisfy(Loan.asksAboutInterest))
        #expect(![Day(2027, 1, 30), Day(2027, 2, 4), Day(2028, 2, 28)].contains(where: Loan.asksAboutInterest))
    }

    @Test func aRateChangeCountsFromItsDay() {
        var loan = S.loan
        loan.rates.append(LoanRate(from: Day(2027, 1, 16), hundredths: 910))
        // 15 days at 8.50%, then 16 at 9.10%.
        #expect(S.ledger(loan: loan).balance(of: S.home, on: Day(2027, 1, 31)) == Money(rupees: -2_400_000) - Money(rupees: 17_957))
        #expect(loan.rate(on: Day(2027, 1, 15)) == 850)
        #expect(loan.rate(on: Day(2027, 1, 16)) == 910)
        // Before the first one that is known, it was that one.
        #expect(loan.rate(on: Day(2020, 1, 1)) == 850)
    }

    @Test func aPaidOffLoanOwesNoInterest() {
        #expect(S.ledger([], [S.figure(0)]).balance(of: S.home, on: Day(2027, 3, 31)) == .zero)
    }

    @Test func aLoanWithoutDetailsGetsNone() {
        #expect(Ledger(accounts: S.accounts, checkpoints: [S.figure(90_000, of: S.car)]).balance(of: S.car, on: Day(2027, 6, 30)) == Money(rupees: -90_000))
    }
}

@Suite struct LoanOutlookTests {
    private func closes(_ ledger: Ledger, _ change: LoanChange = LoanChange()) -> LoanOutlook? { ledger.future(of: S.home, on: S.start, change)?.outlook }

    @Test func withTheEMIOnly() {
        // The same with a payment that adds itself, and before there is one.
        for ledger in [S.ledger(repeats: [S.emi]), S.ledger()] {
            let outlook = closes(ledger)
            #expect(outlook?.closes == Day(2040, 4, 5))
            #expect(outlook?.emisLeft == 160)
            #expect(outlook?.interest == Money(rupees: 1_591_333))
            #expect(outlook?.paid == Money(rupees: 3_991_333))
        }
    }

    @Test func withExtraPaymentsThatRepeat() {
        let outlook = closes(S.ledger(repeats: [S.emi, S.weekly]))
        #expect(outlook?.closes == Day(2036, 1, 14))
        #expect(outlook?.emisLeft == 109)
        #expect(outlook?.interest == Money(rupees: 1_032_541))
    }

    /// 52 payments, and then only the EMI again.
    @Test func withExtraPaymentsThatEnd() {
        var ending = S.weekly
        ending.last = Day(2027, 12, 27)
        let ledger = S.ledger(repeats: [S.emi, ending]), outlook = closes(ledger)
        #expect(outlook?.closes == Day(2039, 7, 5))
        #expect(outlook?.emisLeft == 151)
        #expect(outlook?.interest == Money(rupees: 1_446_121))
        // The day before the last one leaves it out.
        ending.last = Day(2027, 12, 26)
        #expect(closes(S.ledger(repeats: [S.emi, ending]))!.interest > outlook!.interest)
        // Twice as much for ever would be no fair comparison.
        #expect(!ledger.waysToSave(on: S.home, today: S.start).contains { $0.kind == .doubleExtras })
    }

    @Test func financialYearsAddUp() throws {
        let outlook = try #require(closes(S.ledger(repeats: [S.emi, S.weekly])))
        #expect(outlook.years.first == LoanYear(startYear: 2026, interest: Money(rupees: 49_465), paid: Money(rupees: 94_500), owedAtEnd: Money(rupees: 2_354_965)))
        #expect(outlook.years[1] == LoanYear(startYear: 2027, interest: Money(rupees: 191_410), paid: Money(rupees: 378_000), owedAtEnd: Money(rupees: 2_168_375)))
        #expect(outlook.years.last == LoanYear(startYear: 2035, interest: Money(rupees: 10_050), paid: Money(rupees: 312_541), owedAtEnd: .zero))
        #expect(outlook.years.map(\.startYear) == Array(2026...2035))
        #expect(outlook.years.map(\.interest).sum() == outlook.interest)
        #expect(outlook.years.map(\.paid).sum() == outlook.paid)
        #expect(outlook.years.map(\.principal).sum() == Money(rupees: 2_400_000))
        #expect(outlook.years[1].title == "2027–28")
    }

    @Test(arguments: [
        (ExtraPayment(Money(rupees: 5_000), .monthly, from: Day(2027, 1, 15)), Day(2036, 10, 5), 118, 1_123_138),
        (ExtraPayment(Money(rupees: 200_000), nil, from: Day(2027, 2, 1)), Day(2038, 6, 5), 138, 1_227_210),
        (ExtraPayment(Money(rupees: 25_000), .yearly, from: Day(2027, 4, 5)), Day(2038, 6, 5), 138, 1_344_177),
        (ExtraPayment(Money(rupees: 1_500), .weekly, from: Day(2027, 1, 4)), Day(2036, 1, 14), 109, 1_032_541),
    ] as [(ExtraPayment, Day, Int, Int64)])
    func oneMorePayment(_ extra: ExtraPayment, day: Day, emis: Int, interest: Int64) {
        let outlook = closes(S.ledger(repeats: [S.emi]), LoanChange(extra: extra))
        #expect(outlook?.closes == day)
        #expect(outlook?.emisLeft == emis)
        #expect(outlook?.interest == Money(rupees: interest))
    }

    @Test func withoutTheExtraPaymentsOfNow() {
        #expect(closes(S.ledger(repeats: [S.emi, S.weekly]), LoanChange(dropsExtras: true))?.closes == Day(2040, 4, 5))
    }

    @Test func atAnotherRate() {
        let outlook = closes(S.ledger(repeats: [S.emi]), LoanChange(rate: LoanRate(from: Day(2027, 3, 15), hundredths: 910)))
        #expect(outlook?.closes == Day(2041, 2, 5))
        #expect(outlook?.interest == Money(rupees: 1_842_587))
    }

    @Test func anEMIOnThe31stFallsOnTheLastDayOfShortMonths() {
        var loan = S.loan
        loan.emiDay = 31
        let outlook = closes(S.ledger(loan: loan))
        #expect(outlook?.closes == Day(2040, 6, 30))
        #expect(outlook?.emisLeft == 162)
        #expect(outlook?.interest == Money(rupees: 1_635_381))
    }

    @Test func anEMIThatDoesNotCoverTheInterestNeverEnds() {
        let ledger = S.ledger(repeats: [S.emi])
        #expect(ledger.future(of: S.home, on: S.start, LoanChange(emi: Money(rupees: 16_500))) == .never)
        // Just enough takes very long, but ends.
        #expect(closes(ledger, LoanChange(emi: Money(rupees: 17_000)))?.closes == Day(2088, 3, 5))
        // A large payment later still saves it.
        let late = ExtraPayment(Money(rupees: 1_500_000), nil, from: Day(2031, 6, 1))
        #expect(closes(ledger, LoanChange(emi: Money(rupees: 16_500), extra: late)) != nil)
    }

    @Test func hugeFiguresDoNotCrash() {
        var loan = S.loan
        loan.rates = [LoanRate(from: S.start, hundredths: Loan.highestRate)]
        #expect(S.ledger([], [S.figure(900_000_000_000_000)], loan: loan).future(of: S.home, on: S.start) == .never)
    }

    @Test func theLastPaymentIsSmaller() {
        let ledger = S.ledger([], [S.figure(100_000)], repeats: [S.emi])
        let outlook = ledger.future(of: S.home, on: S.start)?.outlook
        #expect(outlook?.closes == Day(2027, 5, 5))
        #expect(outlook?.emisLeft == 5)
        #expect(outlook?.paid == Money(rupees: 101_160))
    }

    @Test func aPaymentEnteredForLaterCounts() {
        let later = S.payment(200_000, on: Day(2027, 2, 1))
        #expect(closes(S.ledger([later], repeats: [S.emi]))?.closes == Day(2038, 6, 5))
    }

    @Test func nothingToSayWithoutAFigureOrDetails() {
        #expect(S.ledger([], []).future(of: S.home, on: S.start) == nil)
        #expect(S.ledger().future(of: S.car, on: S.start) == nil)
        #expect(S.ledger([], [S.figure(0)]).future(of: S.home, on: S.start) == .paidOff)
    }

    /// Payments that came in since don't move the closing day.
    @Test func itStaysTheSameAsDaysPass() {
        let start = S.ledger(repeats: [S.emi, S.weekly]), later = Day(2027, 6, 18), due = start.dueRepeats(on: later)
        let ledger = S.ledger(due.entries, repeats: due.rules), outlook = ledger.future(of: S.home, on: later)?.outlook
        #expect(outlook?.closes == Day(2036, 1, 14))
        #expect(outlook?.emisLeft == 109 - 6)
    }
}

@Suite struct LoanPlanningTests {
    let ledger = S.ledger(repeats: [S.emi])

    @Test func theEMIForATenure() {
        #expect(Loan.emi(toClose: Money(rupees: 2_400_000), in: 180, rate: 850) == Money(rupees: 23_634))
        #expect(Loan.emi(toClose: Money(rupees: 120_000), in: 12, rate: 0) == Money(rupees: 10_000))
        #expect(Loan.emi(toClose: Money(rupees: 120_000), in: 0, rate: 850) == nil)
    }

    @Test func theExtraItTakesToFinishByAMonth() throws {
        let first = Day(2027, 1, 15), goal = Month(2034, 12)
        let extra = try #require(ledger.extraNeeded(toClose: S.home, by: goal, .monthly, from: first, on: S.start))
        func month(_ amount: Money) -> Month? { ledger.future(of: S.home, on: S.start, LoanChange(extra: ExtraPayment(amount, .monthly, from: first)))?.outlook?.closes.inMonth }
        #expect(extra.paise % 10_000 == 0)
        #expect(try #require(month(extra)) <= goal)
        #expect(try #require(month(extra - Money(rupees: 100))) > goal)
    }

    @Test func noExtraIsNeededWhenItEndsInTimeAnyway() {
        #expect(ledger.extraNeeded(toClose: S.home, by: Month(2040, 4), .monthly, from: Day(2027, 1, 15), on: S.start) == .zero)
    }

    @Test func nothingIsEnoughForAMonthBeforeTheFirstPayment() {
        #expect(ledger.extraNeeded(toClose: S.home, by: Month(2027, 1), .monthly, from: Day(2027, 2, 15), on: S.start) == nil)
    }

    @Test func otherWaysStartWithTheLargestSaving() {
        let ways = S.ledger(repeats: [S.emi, S.weekly]).waysToSave(on: S.home, today: S.start)
        #expect(ways.map(\.saved) == ways.map(\.saved).sorted(by: >))
        #expect(ways.allSatisfy { $0.saved > .zero && $0.monthsSooner > 0 })
        #expect(ways.contains { $0.kind == .extra(Money(rupees: 10_000), .monthly) })
        #expect(ways.contains { $0.kind == .doubleExtras })
        #expect(ways.contains { $0.kind == .oneMoreEMI })
        // Rounding up to ₹30,000 is the same as ₹5,000 more every month, so it is there once.
        #expect(!ways.contains { $0.kind == .roundedEMI(Money(rupees: 30_000)) })
        var odd = S.emi, loan = S.loan
        (odd.entry.amount, loan.emi) = (Money(rupees: 25_400), Money(rupees: 25_400))
        #expect(S.ledger(repeats: [odd], loan: loan).waysToSave(on: S.home, today: S.start).contains { $0.kind == .roundedEMI(Money(rupees: 30_000)) })
        #expect(ways.contains { $0.kind == .raisedEMI(percent: 5) })
        // There is nothing to double without extra payments.
        #expect(!ledger.waysToSave(on: S.home, today: S.start).contains { $0.kind == .doubleExtras })
    }

    @Test func anEMIThatGrowsEveryYear() {
        let outlook = ledger.future(of: S.home, on: S.start, LoanChange(emiRise: 5))?.outlook
        #expect(outlook?.closes == Day(2036, 9, 5))
        #expect(outlook?.interest == Money(rupees: 1_221_001))
    }
}

@Suite struct LoanDueTests {
    @Test func onesWithALastDayStopAfterIt() {
        var ending = S.weekly
        ending.last = Day(2027, 1, 18)
        #expect(ending.left == 3 && !ending.hasEnded)
        let due = S.ledger(repeats: [ending]).dueRepeats(on: Day(2027, 3, 1))
        #expect(due.entries.map(\.day) == [Day(2027, 1, 4), Day(2027, 1, 11), Day(2027, 1, 18)])
        #expect(due.rules.first?.hasEnded == true && due.rules.first?.left == 0)
        #expect(S.ledger(repeats: [ending]).stillToCome(after: Day(2027, 1, 11)).count == 1)
        #expect(S.weekly.left == nil && !S.weekly.hasEnded)
    }

    @Test func theLastOneTakesOnlyWhatIsOwedAndNothingFollows() {
        let ledger = S.ledger([], [S.figure(40_000)], repeats: [S.emi]), due = ledger.dueRepeats(on: Day(2027, 4, 30))
        // 25,000 in January, then the rest with its interest in February.
        #expect(due.entries.map(\.day) == [Day(2027, 1, 5), Day(2027, 2, 5)])
        #expect(due.entries.last?.amount == Money(rupees: 15_146))
        let after = S.ledger(due.entries, [S.figure(40_000)], repeats: due.rules)
        #expect(after.balance(of: S.home, on: Day(2027, 4, 30)) == .zero)
        #expect(after.future(of: S.home, on: Day(2027, 4, 30)) == .paidOff)
        #expect(after.dueRepeats(on: Day(2027, 8, 31)).entries.isEmpty)
        #expect(after.stillToCome(after: Day(2027, 5, 1)).spent == .zero)
        #expect(after.stillDue(after: Day(2027, 5, 1)) == .zero)
    }

    /// Nobody opened the app for weeks. Then it adds the same as on each day by itself.
    @Test func moneyTakenFromTheLoanCountsForTheNextPayment() {
        let fee = RepeatRule(id: UUID(), createdAt: S.at(S.start), entry: EntryTemplate(kind: .expense, amount: Money(rupees: 700), accountID: S.home), frequency: .monthly,
                             start: Day(2027, 1, 7), doneThrough: S.start)
        let ledger = S.ledger([], [S.figure(20_000)], repeats: [S.emi, fee]), due = ledger.dueRepeats(on: Day(2027, 2, 28)).entries
        #expect(due.filter(\.paysLoan).count == 2)
        #expect(S.ledger(due, [S.figure(20_000)]).balance(of: S.home, on: Day(2027, 2, 5)) == .zero)
    }

    @Test func otherRepeatsAreLeftAlone() {
        let other = S.rule(300, .monthly, from: Day(2027, 1, 9), to: Sample.savings)
        #expect(S.ledger([], [S.figure(0)], repeats: [S.emi, other]).dueRepeats(on: Day(2027, 2, 28)).entries.map(\.amount) == [Money(rupees: 300), Money(rupees: 300)])
    }

    @Test func withoutAFigureNothingIsCut() {
        #expect(S.ledger([], [], repeats: [S.emi]).dueRepeats(on: Day(2027, 1, 31)).entries.map(\.amount) == [Money(rupees: 25_000)])
    }
}

@Suite struct LoanShortfallTests {
    private func bank(_ rupees: Int64) -> Checkpoint { Checkpoint(target: .account(Sample.bank), day: S.start, at: S.at(S.start), amount: Money(rupees: rupees)) }

    @Test func itSaysHowMuchIsMissingForTheNextEMI() {
        let ledger = S.ledger([], [S.figure(2_400_000), bank(18_000)], repeats: [S.emi])
        #expect(ledger.shortfall(of: S.home, on: S.start) == LoanShortfall(accountID: Sample.bank, day: Day(2027, 1, 5), emi: Money(rupees: 25_000), missing: Money(rupees: 7_000)))
    }

    @Test func moneyThatComesInTimeCounts() {
        let salary = RepeatRule(id: UUID(), createdAt: S.at(S.start), entry: EntryTemplate(kind: .transfer, amount: Money(rupees: 30_000), accountID: Sample.savings, toAccountID: Sample.bank),
                                frequency: .monthly, start: Day(2027, 1, 5), doneThrough: S.start)
        #expect(S.ledger([], [S.figure(2_400_000), bank(18_000)], repeats: [S.emi, salary]).shortfall(of: S.home, on: S.start) == nil)
    }

    @Test func anExtraPaymentBeforeItCountsToo() {
        // 1,500 goes out on the 4th.
        #expect(S.ledger([], [S.figure(2_400_000), bank(26_000)], repeats: [S.emi, S.weekly]).shortfall(of: S.home, on: S.start)?.missing == Money(rupees: 500))
    }

    @Test func nothingToSayWhenThereIsEnoughOrItIsUnknown() {
        #expect(S.ledger([], [S.figure(2_400_000), bank(25_000)], repeats: [S.emi]).shortfall(of: S.home, on: S.start) == nil)
        #expect(S.ledger([], [S.figure(2_400_000)], repeats: [S.emi]).shortfall(of: S.home, on: S.start) == nil)
        #expect(S.ledger([], [S.figure(2_400_000), bank(0)]).shortfall(of: S.home, on: S.start) == nil)
    }
}

@Suite struct LoanCheckTests {
    private func problem(_ change: (inout Loan) -> Void) -> LoanProblem? {
        var loan = S.loan
        change(&loan)
        do { _ = try loan.checked(); return nil } catch { return error as? LoanProblem }
    }

    @Test func itSaysWhatIsMissing() {
        #expect(problem { _ in } == nil)
        #expect(problem { $0.disbursed = .zero } == .disbursedMissing)
        #expect(problem { $0.sanctioned = Money(rupees: 10) } == .moreThanSanctioned)
        #expect(problem { $0.sanctioned = nil } == nil)
        #expect(problem { $0.rates = [] } == .rateMissing)
        #expect(problem { $0.rates[0].hundredths = Loan.highestRate + 1 } == .rateTooHigh)
        #expect(problem { $0.emi = .zero } == .emiMissing)
        #expect(problem { $0.emiDay = 32 } == .dayMissing)
    }

    @Test func ratesAreKeptInOrderWithOneForEachDay() throws {
        var loan = S.loan
        loan.setRate(LoanRate(from: Day(2026, 6, 1), hundredths: 800))
        loan.setRate(LoanRate(from: Day(2025, 6, 1), hundredths: 900))
        loan.setRate(LoanRate(from: Day(2026, 6, 1), hundredths: 825))
        #expect(loan.rates.map(\.hundredths) == [850, 900, 825])
    }

    @Test func howMuchIsPaidOff() {
        #expect(S.loan.paidOff(owed: Money(rupees: 2_100_000)) == 0.25)
        #expect(S.loan.paidOff(owed: Money(rupees: 2_900_000)) == 0)
        #expect(S.loan.paidOff(owed: .zero) == 1)
    }

    @Test func aRateAsText() {
        #expect(Loan.text(ofRate: 810) == "8.10%")
        #expect(Loan.text(ofRate: 1_005) == "10.05%")
    }
}

@Suite struct LoanReminderTests {
    let on = ReminderSettings(loans: true), ten = 10 * 60
    let bank = Checkpoint(target: .account(Sample.bank), day: S.start, at: S.at(S.start), amount: Money(rupees: 18_000))

    private func ledger(_ rules: [RepeatRule] = [S.emi], hidden: Bool = false) -> Ledger {
        let accounts = S.accounts.map { account in
            var account = account
            if account.id == S.home { account.isHidden = hidden }
            return account
        }
        return Ledger(accounts: accounts, checkpoints: [S.figure(2_400_000), bank], repeats: rules, loans: [S.loan])
    }

    @Test func threeDaysBeforeAnEMIThatWouldFailAndTheDayBefore() {
        let all = ledger().reminders(on, on: S.start, after: ten)
        #expect(all.map(\.day) == [Day(2027, 1, 2), Day(2027, 1, 4)])
        #expect(all.allSatisfy { $0.about == .shortForLoan(S.home, emiDay: Day(2027, 1, 5)) } && Set(all.map(\.id)).count == 2)
        #expect(on.isOn)
        #expect(ledger().reminders(ReminderSettings(bills: true, balances: false), on: S.start, after: ten).isEmpty)
    }

    @Test func nothingWhenThereIsEnough() {
        var salary = S.rule(50_000, .monthly, from: Day(2027, 1, 5))
        salary.entry = EntryTemplate(kind: .income, amount: Money(rupees: 50_000), accountID: Sample.bank)
        #expect(ledger([S.emi, salary]).reminders(on, on: S.start, after: ten).isEmpty)
        #expect(ledger([]).reminders(on, on: S.start, after: ten).isEmpty)
        #expect(ledger(hidden: true).reminders(on, on: S.start, after: ten).isEmpty)
    }

    @Test func onlyWhatIsStillToCome() {
        // Three days before has passed, and the day before is today.
        #expect(ledger().reminders(on, on: Day(2027, 1, 4), after: 8 * 60).map(\.day) == [Day(2027, 1, 4)])
        #expect(ledger().reminders(on, on: Day(2027, 1, 4), after: ten).isEmpty)
    }

    @Test func theSettingSurvivesSaving() throws {
        #expect(try JSONDecoder().decode(ReminderSettings.self, from: JSONEncoder().encode(on)) == on)
        #expect(try JSONDecoder().decode(ReminderSettings.self, from: Data(#"{"bills":true}"#.utf8)) == ReminderSettings(bills: true))
    }
}
