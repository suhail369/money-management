import Foundation

/// What the loan form edits: the account, its details and the payment of its EMI.
public struct LoanDraft: Hashable, Sendable {
    public let id: UUID
    /// It has no details yet. Its account can be there already.
    public let isNew: Bool
    public var name = ""
    /// Only asked for a new one. After that it is confirmed like any balance.
    public var owed: Money?
    /// Whether the interest of the month is in that figure. Only used around the end of a month. Nil for what is usual then.
    public var hasInterest: Bool?
    public var sanctioned: Money?
    public var disbursed: Money?
    /// In hundredths of a percent.
    public var rate: Int?
    public var emi: Money?
    /// Zero until chosen.
    public var emiDay = 0
    public var firstEMI: Day?
    public var bankMonths: Int?
    /// Nil when the user adds each EMI by hand.
    public var payFrom: UUID?
    public var categoryID: UUID?

    public init(id: UUID = UUID(), isNew: Bool = true) { (self.id, self.isNew) = (id, isNew) }

    /// The details it saves.
    public func loan(replacing old: Loan?, today: Day) throws -> Loan {
        guard !isNew || owed.map({ $0 > .zero }) ?? false else { throw LoanProblem.owedMissing }
        guard let disbursed else { throw LoanProblem.disbursedMissing }
        guard let rate else { throw LoanProblem.rateMissing }
        guard let emi else { throw LoanProblem.emiMissing }
        var loan = old ?? Loan(id: id, disbursed: disbursed, rates: [LoanRate(from: min(firstEMI ?? today, today), hundredths: rate)], emi: emi, emiDay: emiDay)
        (loan.sanctioned, loan.disbursed, loan.emi, loan.emiDay, loan.firstEMI) = (sanctioned, disbursed, emi, emiDay, firstEMI)
        // It was typed wrong. A real change has its own day, and is made on its own screen.
        if loan.rate(on: today) != rate, let place = loan.rates.lastIndex(where: { $0.from <= today }) ?? loan.rates.indices.first { loan.rates[place].hundredths = rate }
        if loan.bankMonths != bankMonths { (loan.bankMonths, loan.bankMonthsOn) = (bankMonths, bankMonths.map { _ in today }) }
        return try loan.checked()
    }

    /// The payment of its EMI, or nil when the user adds each one. Whatever is due today was paid already.
    public func payment(for loan: Loan, replacing old: RepeatRule?, now: Date, today: Day) -> RepeatRule? {
        guard let payFrom else { return nil }
        var rule = old ?? RepeatRule(id: loan.emiRuleID, createdAt: now, entry: EntryTemplate(kind: .expense, amount: loan.emi, accountID: payFrom, toAccountID: id, note: "\(name.trimmed) EMI"),
                                     frequency: .monthly, start: today, doneThrough: today)
        (rule.entry.amount, rule.entry.accountID, rule.entry.categoryID) = (loan.emi, payFrom, categoryID)
        if old == nil || old?.start.day != loan.emiDay {
            rule.start = Day(today.year, 1, loan.emiDay)
            rule.doneThrough = max(today, loan.firstEMI?.adding(days: -1) ?? today)
        }
        return rule
    }
}

/// What the payment form edits: money that goes to a loan once, or again and again.
public struct LoanPaymentDraft: Hashable, Sendable {
    public let id: UUID
    public let loanID: UUID
    public let isNew: Bool
    public var amount: Money?
    /// Nil for one payment.
    public var frequency: Frequency?
    public var first: Day
    /// The day a repeating one ends. Nil goes on until the loan is paid off.
    public var last: Day?
    public var accountID: UUID?
    public var categoryID: UUID?
    /// Empty gets the usual one.
    public var note = ""
    /// The answers for a payment of today, when a figure was confirmed today.
    public var isInLoanFigure = false
    public var isInAccountFigure = false

    public init(id: UUID = UUID(), loanID: UUID, first: Day) { (self.id, self.loanID, self.first, isNew) = (id, loanID, first, true) }

    /// To change one that repeats.
    public init(_ rule: RepeatRule) {
        (id, loanID, first, isNew) = (rule.id, rule.entry.toAccountID ?? rule.id, rule.next, false)
        (amount, frequency, last, accountID, categoryID, note) = (rule.entry.amount, rule.frequency, rule.last, rule.entry.accountID, rule.entry.categoryID, rule.entry.note)
    }

    /// The EMI itself comes once a month.
    public var isEMI: Bool { id == Loan.emiRuleID(of: loanID) }

    public func entry(loanName: String) throws -> EntryTemplate {
        guard let accountID else { throw LoanProblem.accountMissing }
        let usual = isEMI ? "\(loanName) EMI" : "\(loanName) extra payment"
        return EntryTemplate(kind: .expense, amount: amount ?? .zero, accountID: accountID, toAccountID: loanID, categoryID: categoryID, note: note.trimmed.isEmpty ? usual : note.trimmed)
    }

    /// The payment as it repeats. Nil for one that comes once.
    public func rule(_ entry: EntryTemplate, replacing old: RepeatRule?, now: Date, today: Day) throws -> RepeatRule? {
        guard let frequency else { return nil }
        var rule = RepeatRule(id: id, createdAt: now, entry: entry, frequency: frequency, start: max(first, today), doneThrough: max(first, today).adding(days: -1))
        if let old {
            // Keeps its place at the end of the month when its day stays the same.
            let terms = RepeatTerms(frequency, next: first == old.next && frequency == old.frequency ? nil : max(first, today.adding(days: 1)))
            rule = old.changed(to: entry, terms, today: today)
        }
        rule.last = last
        guard !rule.hasEnded else { throw LoanProblem.lastTooEarly }
        return rule
    }
}

extension Ledger {
    /// The details of a loan to change them, or of a loan account that has none yet.
    public func loanDraft(_ id: UUID, categories: CategoryTree, today: Day) -> LoanDraft {
        var draft = LoanDraft(id: id, isNew: loan(id) == nil)
        (draft.name, draft.owed) = (account(id)?.name ?? "", owed(on: id, today).flatMap { $0 > .zero ? $0 : nil })
        let payment = emiRule(of: id)
        (draft.payFrom, draft.categoryID) = (payment?.entry.accountID, payment == nil ? categories.forLoans : payment?.entry.categoryID)
        if let loan = loan(id) {
            (draft.sanctioned, draft.disbursed, draft.rate) = (loan.sanctioned, loan.disbursed, loan.rate(on: today))
            (draft.emi, draft.emiDay, draft.firstEMI, draft.bankMonths) = (loan.emi, loan.emiDay, loan.firstEMI, loan.bankMonths)
        }
        return draft
    }

    /// An extra payment from the account and in the category of the EMI.
    public func loanPayment(to loanID: UUID, categories: CategoryTree, on day: Day, id: UUID = UUID()) -> LoanPaymentDraft {
        var draft = LoanPaymentDraft(id: id, loanID: loanID, first: day)
        let last = payments(to: loanID).first?.entry ?? entries.last { $0.toAccountID == loanID && $0.paysLoan }.map(EntryTemplate.init)
        (draft.frequency, draft.accountID) = (.monthly, last?.accountID ?? self.draft(.expense, on: day).accountID)
        draft.categoryID = last == nil ? categories.forLoans : last?.categoryID
        return draft
    }
}

extension CategoryTree {
    /// The one that is most likely meant for loan payments.
    public var forLoans: UUID? {
        let expenses = all.filter { $0.kind == .expense }
        return ["home loan", "loan", "emi"].lazy.compactMap { word in expenses.first { $0.name.localizedCaseInsensitiveContains(word) } }.first?.id
    }
}

extension String {
    fileprivate var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
