import Foundation
import MoneyCore
import SwiftData
import Testing
@testable import MoneyStorage

@MainActor @Suite struct LoanStoreTests {
    let clock = Clock(Day(2027, 1, 1))
    let today = Day(2027, 1, 1)
    let bank = Account(name: "Main Bank", group: .bank), other = Account(name: "Other Bank", group: .bank)
    let home = MoneyCategory(name: "Flat loan"), loanID = UUID()

    func open(_ container: ModelContainer) throws -> MoneyStore { try MoneyStore(container: container, now: { [clock] in clock.now }) }

    func makeStore(_ container: ModelContainer? = nil) throws -> MoneyStore {
        let store = try open(container ?? MoneyStore.container(at: nil))
        try store.save(bank, figure: Money(rupees: 60_000))
        try store.save(other, figure: Money(rupees: 50_000))
        try store.save(home)
        clock.now += 60
        return store
    }

    /// ₹24,00,000 owed at 8.50%, with ₹25,000 on the 5th from the bank.
    var draft: LoanDraft {
        var draft = LoanDraft(id: loanID)
        (draft.name, draft.owed, draft.sanctioned, draft.disbursed) = ("Flat", Money(rupees: 2_400_000), Money(rupees: 3_000_000), Money(rupees: 2_800_000))
        (draft.rate, draft.emi, draft.emiDay, draft.firstEMI, draft.bankMonths) = (850, Money(rupees: 25_000), 5, Day(2023, 6, 5), 300)
        (draft.payFrom, draft.categoryID) = (bank.id, home.id)
        return draft
    }

    func weekly(_ rupees: Int64 = 1_500, from day: Day = Day(2027, 1, 4)) -> LoanPaymentDraft {
        var payment = LoanPaymentDraft(loanID: loanID, first: day)
        (payment.amount, payment.frequency, payment.accountID, payment.categoryID) = (Money(rupees: rupees), .weekly, bank.id, home.id)
        return payment
    }

    func pass(to day: Day, _ store: MoneyStore) {
        clock.now = day.date()
        store.refreshToday()
    }

    // MARK: Adding one

    @Test func theFormSavesEverythingAtOnce() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container)
        try store.save(draft)
        let loan = try #require(store.ledger.loan(loanID)), emi = try #require(store.ledger.emiRule(of: loanID))
        #expect(store.ledger.account(loanID)?.group == .loan && store.ledger.account(loanID)?.name == "Flat")
        #expect(store.ledger.owed(on: loanID, today) == Money(rupees: 2_400_000))
        #expect(loan.rate(on: today) == 850 && loan.bankMonths == 300 && loan.bankMonthsOn == today && loan.firstEMI == Day(2023, 6, 5))
        #expect(emi.next == Day(2027, 1, 5) && emi.entry.amount == Money(rupees: 25_000) && emi.entry.accountID == bank.id && emi.entry.categoryID == home.id)
        #expect(emi.entry.note == "Flat EMI")
        #expect(store.ledger.future(of: loanID, on: today)?.outlook?.closes == Day(2040, 4, 5))
        #expect(try open(container).backup().state == store.backup().state)
    }

    @Test func aMistakeSavesNothing() throws {
        let store = try makeStore(), before = store.backup().state
        for (change, problem) in [({ $0.owed = nil }, .owedMissing), ({ $0.disbursed = nil }, .disbursedMissing), ({ $0.rate = nil }, .rateMissing), ({ $0.emi = nil }, .emiMissing),
                                  ({ $0.emiDay = 0 }, .dayMissing), ({ $0.sanctioned = Money(rupees: 5) }, .moreThanSanctioned)] as [((inout LoanDraft) -> Void, LoanProblem)] {
            var draft = draft
            change(&draft)
            #expect(throws: problem) { try store.save(draft) }
        }
        var draft = draft
        draft.name = " main bank "
        #expect(throws: StoreError.nameTaken) { try store.save(draft) }
        #expect(store.backup().state == before)
    }

    @Test func aLoanAccountThatIsThereGetsDetails() throws {
        let store = try makeStore()
        try store.save(Account(id: loanID, name: "Old loan", group: .loan), figure: Money(rupees: -2_500_000))
        clock.now += 60
        var draft = store.ledger.loanDraft(loanID, categories: store.categories, today: today)
        #expect(draft.isNew && draft.name == "Old loan" && draft.owed == Money(rupees: 2_500_000) && draft.categoryID == home.id)
        (draft.owed, draft.disbursed, draft.rate, draft.emi, draft.emiDay) = (Money(rupees: 2_400_000), Money(rupees: 2_800_000), 850, Money(rupees: 25_000), 5)
        try store.save(draft)
        #expect(store.ledger.owed(on: loanID, today) == Money(rupees: 2_400_000))
        // Nobody pays it by itself yet.
        #expect(store.ledger.repeats.isEmpty)
        #expect(store.ledger.accounts.count == 3)
    }

    @Test func anEMIOfTheLastDayOfTheMonthStaysThere() throws {
        let store = try makeStore()
        var draft = draft
        draft.emiDay = 31
        try store.save(draft)
        pass(to: Day(2027, 4, 1), store)
        #expect(store.ledger.entries.map(\.day) == [Day(2027, 1, 31), Day(2027, 2, 28), Day(2027, 3, 31)])
    }

    @Test func theFirstEMICanBeMonthsAway() throws {
        let store = try makeStore()
        var draft = draft
        draft.firstEMI = Day(2027, 4, 5)
        try store.save(draft)
        #expect(store.ledger.emiRule(of: loanID)?.next == Day(2027, 4, 5))
        draft.payFrom = nil
        try store.save(draft)
        #expect(store.ledger.emiRule(of: loanID) == nil)
        #expect(store.ledger.nextEMI(of: try #require(store.ledger.loan(loanID)), after: today) == Day(2027, 4, 5))
    }

    // MARK: Changing one

    @Test func theFormChangesIt() throws {
        let store = try makeStore()
        try store.save(draft)
        var changed = store.ledger.loanDraft(loanID, categories: store.categories, today: today)
        #expect(!changed.isNew && changed.payFrom == bank.id && changed.emiDay == 5 && changed.rate == 850)
        (changed.name, changed.rate, changed.emi, changed.emiDay, changed.payFrom) = ("My flat", 875, Money(rupees: 26_000), 12, other.id)
        try store.save(changed)
        let emi = try #require(store.ledger.emiRule(of: loanID))
        #expect(store.ledger.account(loanID)?.name == "My flat")
        #expect(store.ledger.loan(loanID)?.rates.map(\.hundredths) == [875])
        #expect(emi.next == Day(2027, 1, 12) && emi.entry.amount == Money(rupees: 26_000) && emi.entry.accountID == other.id)
        #expect(store.ledger.checkpoints.count { $0.target == .account(loanID) } == 1)
        changed.payFrom = nil
        try store.save(changed)
        #expect(store.ledger.repeats.isEmpty && store.ledger.loan(loanID)?.emi == Money(rupees: 26_000))
    }

    @Test func aNewRateAndEMIAlsoChangeThePayment() throws {
        let store = try makeStore()
        try store.save(draft)
        let before = store.backup().state, undo = store.undo(ofLoan: loanID)
        var loan = try #require(store.ledger.loan(loanID))
        loan.setRate(LoanRate(from: Day(2027, 1, 15), hundredths: 910))
        loan.emi = Money(rupees: 27_000)
        try store.save(loan)
        #expect(store.ledger.emiRule(of: loanID)?.entry.amount == Money(rupees: 27_000))
        try store.send(undo)
        #expect(store.backup().state == before)
    }

    @Test func aChangedPaymentAlsoChangesTheEMI() throws {
        let store = try makeStore()
        try store.save(draft)
        var payment = LoanPaymentDraft(try #require(store.ledger.emiRule(of: loanID)))
        payment.amount = Money(rupees: 28_000)
        payment.first = Day(2027, 1, 9)
        let undo = try store.save(payment)
        #expect(store.ledger.loan(loanID)?.emi == Money(rupees: 28_000) && store.ledger.loan(loanID)?.emiDay == 9)
        try store.send(undo)
        #expect(store.ledger.loan(loanID)?.emi == Money(rupees: 25_000) && store.ledger.loan(loanID)?.emiDay == 5)
    }

    @Test func detailsCanGoAndTheAccountStays() throws {
        let store = try makeStore()
        try store.save(draft)
        let before = store.backup().state, undo = store.undo(ofLoan: loanID)
        try store.removeLoanDetails(loanID)
        #expect(store.ledger.loans.isEmpty && store.ledger.account(loanID) != nil && store.ledger.repeats.count == 1)
        try store.send(undo)
        #expect(store.backup().state == before)
    }

    @Test func itCannotBecomeABankAccount() throws {
        let store = try makeStore()
        try store.save(draft)
        var account = try #require(store.ledger.account(loanID))
        account.group = .bank
        #expect(throws: StoreError.loanTypeFixed) { try store.save(account, figure: nil) }
        try store.save(Account(name: "Small loan", group: .loan), figure: nil)
        var free = try #require(store.ledger.accounts.last)
        free.group = .bank
        try store.save(free, figure: nil)
    }

    // MARK: Paying

    @Test func paymentsComeInByThemselvesAndLowerBoth() throws {
        let store = try makeStore()
        try store.save(draft)
        try store.save(weekly())
        pass(to: Day(2027, 1, 11), store)
        #expect(store.ledger.entries.count == 3)
        #expect(store.ledger.owed(on: loanID, store.today) == Money(rupees: 2_400_000 - 28_000))
        #expect(store.ledger.balance(of: bank.id, on: store.today) == Money(rupees: 60_000 - 28_000))
        #expect(store.ledger.entries.allSatisfy { $0.paysLoan && $0.categoryID == home.id })
    }

    @Test func oneOfTodayIsAskedAboutAndCanBeUndone() throws {
        let store = try makeStore()
        try store.save(draft)
        clock.now += 60
        let before = store.backup().state
        var payment = weekly(from: today)
        payment.isInLoanFigure = false
        let undo = try store.save(payment)
        #expect(store.ledger.owed(on: loanID, today) == Money(rupees: 2_398_500))
        try store.send(undo)
        #expect(store.backup().state == before)
        payment.isInLoanFigure = true
        try store.save(payment)
        #expect(store.ledger.owed(on: loanID, today) == Money(rupees: 2_400_000))
    }

    @Test func onesWithALastDayGoAfterIt() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container)
        try store.save(draft)
        var payment = weekly()
        payment.last = Day(2027, 1, 18)
        try store.save(payment)
        let rule = try #require(store.ledger.repeats.first { $0.id == payment.id })
        #expect(rule.last == Day(2027, 1, 18) && LoanPaymentDraft(rule).last == rule.last)
        #expect(try open(container).backup().state == store.backup().state)
        #expect(try Backup(data: store.backup().data()).state == store.backup().state)

        pass(to: Day(2027, 1, 11), store)
        let late = store.undo(ofRepeat: rule.id)
        #expect(store.ledger.repeats.contains { $0.id == rule.id })
        pass(to: Day(2027, 1, 18), store)
        #expect(store.ledger.entries.count { $0.repeatID == rule.id } == 3)
        #expect(store.ledger.payments(to: loanID).map(\.id) == [Loan.emiRuleID(of: loanID)])
        pass(to: Day(2027, 3, 1), store)
        // An old Undo can't start it again.
        try store.send(late)
        #expect(store.ledger.entries.count { $0.repeatID == rule.id } == 3)
        #expect(!store.ledger.repeats.contains { $0.id == rule.id })
    }

    @Test func theLastDayCanBeChangedAndTakenAway() throws {
        let store = try makeStore()
        try store.save(draft)
        var payment = weekly()
        payment.last = Day(2027, 1, 3)
        #expect(throws: LoanProblem.lastTooEarly) { try store.save(payment) }
        payment.last = Day(2027, 1, 4)
        try store.save(payment)
        let before = store.backup().state
        var changed = LoanPaymentDraft(try #require(store.ledger.repeats.first { $0.id == payment.id }))
        changed.last = nil
        let undo = try store.save(changed)
        #expect(store.ledger.repeats.first { $0.id == payment.id }?.last == nil)
        try store.send(undo)
        #expect(store.backup().state == before)
        // One that comes once has no end, and an EMI goes on until the loan is paid off.
        var once = weekly()
        (once.frequency, once.last) = (nil, Day(2027, 1, 1))
        try store.save(once)
        #expect(store.ledger.entries.map(\.day) == [Day(2027, 1, 4)])
        var emi = try #require(store.ledger.emiRule(of: loanID))
        emi.last = Day(2027, 6, 5)
        try store.save(emi)
        #expect(store.ledger.emiRule(of: loanID)?.last == nil)
    }

    @Test func oneThatComesOnce() throws {
        let store = try makeStore()
        try store.save(draft)
        let before = store.backup().state
        var payment = weekly(1_00_000, from: Day(2027, 2, 1))
        payment.frequency = nil
        let undo = try store.save(payment)
        #expect(store.ledger.entries.count == 1 && store.ledger.repeats.count == 1)
        #expect(store.ledger.entries.first?.toAccountID == loanID && store.ledger.entries.first?.note == "Flat extra payment")
        try store.send(undo)
        #expect(store.backup().state == before)
    }

    @Test func aPaymentNeedsAnAmountAndAnAccount() throws {
        let store = try makeStore()
        try store.save(draft)
        var payment = weekly(0)
        #expect(throws: StoreError.amountMissing) { try store.save(payment) }
        (payment.amount, payment.accountID) = (Money(rupees: 5), nil)
        #expect(throws: LoanProblem.accountMissing) { try store.save(payment) }
        payment.accountID = loanID
        #expect(throws: StoreError.sameAccount) { try store.save(payment) }
    }

    @Test func anEntryKeepsTheLoanItPays() throws {
        let store = try makeStore()
        try store.save(draft)
        pass(to: Day(2027, 1, 5), store)
        var changed = store.ledger.draft(editing: try #require(store.ledger.entries.first))
        changed.amount = Money(rupees: 20_000)
        try store.save(store.entry(from: changed))
        #expect(store.ledger.owed(on: loanID, store.today) == Money(rupees: 2_380_000))
        // Only a loan can be paid like that.
        changed.toAccountID = other.id
        #expect(try store.entry(from: changed).toAccountID == nil)
    }

    @Test func aPaymentIsNeverASubscription() throws {
        let store = try makeStore()
        try store.save(draft)
        var rule = try #require(store.ledger.emiRule(of: loanID))
        rule.subscription = Subscription(since: today)
        try store.save(rule)
        #expect(store.ledger.emiRule(of: loanID)?.subscription == nil)
    }

    // MARK: Confirming

    @Test func theAnswerAboutInterestBelongsToItsFigure() throws {
        let store = try makeStore()
        try store.save(draft)
        pass(to: Day(2027, 1, 31), store)
        // The app has January's interest in it, and the bank adds it tonight. So nothing is off.
        let owed = Money(rupees: 2_375_000)
        try store.confirm(.account(loanID), amount: -owed, pending: [], hasInterest: false)
        #expect(store.ledger.owed(on: loanID, store.today) == owed)
        #expect(store.confirmations(for: .account(loanID)).first?.correction == .zero)
        pass(to: Day(2027, 2, 1), store)
        let interest = try #require(store.ledger.owed(on: loanID, store.today)) - owed
        #expect(interest == Money(rupees: 17_169))

        try store.confirm(.account(loanID), amount: -owed, pending: [], hasInterest: true)
        #expect(store.ledger.owed(on: loanID, Day(2027, 2, 2)) == owed)
        try store.confirm(.account(loanID), amount: -owed, pending: [], hasInterest: false)
        #expect(store.ledger.owed(on: loanID, Day(2027, 2, 2)) == owed + interest)
    }

    // MARK: History

    /// What the bank wrote before the app knew the loan, which is why it isn't spending.
    private var lines: [LoanLine] {
        [LoanLine(day: Day(2026, 11, 2), kind: .charge, amount: Money(paise: 118_050)), LoanLine(day: Day(2026, 11, 2), kind: .paidOut, amount: Money(rupees: 2_800_000)),
         LoanLine(day: Day(2026, 11, 30), kind: .interest, amount: Money(rupees: 18_918)), LoanLine(day: Day(2026, 12, 5), kind: .payment, amount: Money(rupees: 420_098), isWorkedOut: true)]
    }

    @Test func aHistoryIsKeptWithTheLoanAndIsNoSpending() throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container)
        try store.save(draft)
        let before = store.backup().state, undo = store.undo(ofLoan: loanID)
        var loan = try #require(store.ledger.loan(loanID))
        loan.history = lines
        try store.save(loan)
        #expect(store.ledger.entries.isEmpty && store.ledger.owed(on: loanID, today) == Money(rupees: 2_400_000))
        #expect(store.ledger.past(of: loanID, on: today)?.totals.paid == Money(rupees: 420_098))
        #expect(try open(container).ledger.loan(loanID)?.history == lines)

        let data = try store.backup().data(), new = try MoneyStore(container: MoneyStore.container(at: nil), now: { [clock] in clock.now })
        try new.restore(Backup(data: data))
        #expect(new.ledger.loan(loanID)?.history == lines)
        try store.send(undo)
        #expect(store.backup().state == before)
    }

    /// The forms only know the details.
    @Test func changingTheLoanKeepsItsHistory() throws {
        let store = try makeStore()
        try store.save(draft)
        var loan = try #require(store.ledger.loan(loanID))
        loan.history = lines
        try store.save(loan)
        var form = store.ledger.loanDraft(loanID, categories: store.categories, today: today)
        (form.emi, form.rate) = (Money(rupees: 26_000), 875)
        try store.save(form)
        #expect(store.ledger.loan(loanID)?.history == lines && store.ledger.loan(loanID)?.emi == Money(rupees: 26_000))
        var payment = LoanPaymentDraft(try #require(store.ledger.emiRule(of: loanID)))
        payment.amount = Money(rupees: 27_000)
        try store.save(payment)
        #expect(store.ledger.loan(loanID)?.history == lines && store.ledger.loan(loanID)?.emi == Money(rupees: 27_000))
    }

    @Test func aBackupWithAWrongHistoryIsDamaged() throws {
        let store = try makeStore()
        try store.save(draft)
        var loan = try #require(store.ledger.loan(loanID))
        loan.history = lines
        try store.save(loan)
        let file = try #require(try JSONSerialization.jsonObject(with: Packing.gunzip(store.backup().data())) as? [String: Any])
        for (key, value) in [("kind", "gift"), ("amount", -5), ("day", 20_269_999)] as [(String, Any)] {
            var file = file, loans = try #require(file["loans"] as? [[String: Any]]), history = try #require(loans[0]["history"] as? [[String: Any]])
            history[0][key] = value
            loans[0]["history"] = history
            file["loans"] = loans
            #expect(throws: BackupError.damaged) { try Backup(data: JSONSerialization.data(withJSONObject: file)) }
        }
        // From before there was a history.
        var older = file, loans = try #require(file["loans"] as? [[String: Any]])
        loans[0]["history"] = nil
        older["loans"] = loans
        #expect(try Backup(data: JSONSerialization.data(withJSONObject: older)).state.loans.first?.history == [])
    }

    // MARK: Deleting and keeping

    /// Also without an answer to what should happen to its entries, because it only has payments.
    @Test(arguments: [AccountRemoval.withEntries, nil]) func deletingTheLoanKeepsWhatWasSpent(_ removal: AccountRemoval?) throws {
        let container = try MoneyStore.container(at: nil), store = try makeStore(container)
        try store.save(draft)
        pass(to: Day(2027, 1, 20), store)
        let before = store.backup().state, undo = try store.delete(accountID: loanID, removal)
        #expect(store.ledger.loans.isEmpty && store.ledger.repeats.isEmpty && store.ledger.account(loanID) == nil)
        #expect(store.ledger.entries.map(\.amount) == [Money(rupees: 25_000)] && store.ledger.entries.first?.toAccountID == nil)
        #expect(store.ledger.balance(of: bank.id, on: store.today) == Money(rupees: 35_000))
        #expect(try open(container).ledger.loans.isEmpty)
        try store.send(undo)
        #expect(store.backup().state == before)
    }

    @Test func aBackupHasItAndAnOlderOneOpens() throws {
        let store = try makeStore()
        try store.save(draft)
        try store.save(weekly())
        let data = try store.backup().data(), new = try MoneyStore(container: MoneyStore.container(at: nil), now: { [clock] in clock.now })
        try new.restore(Backup(data: data))
        #expect(new.backup().state == store.backup().state)
        // From before there were loans.
        var file = try #require(try JSONSerialization.jsonObject(with: Packing.gunzip(data)) as? [String: Any])
        #expect(file.removeValue(forKey: "loans") != nil)
        #expect(try Backup(data: JSONSerialization.data(withJSONObject: file)).state.loans.isEmpty)
        // One whose account is missing can't be right.
        file["loans"] = [["id": UUID().uuidString, "disbursed": 100, "rates": [[20_270_101, 850]], "emi": 100, "emiDay": 5]]
        #expect(throws: BackupError.damaged) { try Backup(data: JSONSerialization.data(withJSONObject: file)) }
    }
}
