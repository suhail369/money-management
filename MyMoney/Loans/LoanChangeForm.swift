import MoneyCore
import MoneyStorage
import SwiftUI

/// The bank changed the rate, the EMI or the tenure. Shows the new closing date before anything is saved.
struct LoanChangeForm: View {
    private enum Answer: CaseIterable {
        case keptEMI, newEMI, tenure

        var title: String {
            switch self {
            case .keptEMI: "Kept my EMI"
            case .newEMI: "Changed it"
            case .tenure: "Set a tenure"
            }
        }
    }

    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let loanID: UUID
    /// Nil until typed. Starts with the rate there is now.
    @State private var rate: Int?
    @State private var from: Day?
    @State private var answer = Answer.keptEMI
    @State private var emi: Money?
    @State private var months: Int?
    private let startsWithRate: Bool

    init(loanID: UUID, rate: Int?) {
        self.loanID = loanID
        startsWithRate = rate != nil
        _rate = State(initialValue: rate)
    }

    var body: some View {
        if let loan = store.ledger.loan(loanID) {
            FormSheet(title: "Change rate, EMI or tenure", buttonTitle: "Save", edited: [rate, from, answer, emi, months], save: { try save(loan) }) {
                RateField(label: "Interest rate", hint: "It is \(Loan.text(ofRate: loan.rate(on: store.today))) now. Leave it if only the EMI changed.", rate: $rate)
                FormBox { DateLine(title: "From", date: Binding { day.date() } set: { from = Day($0) }, range: earliest(loan).date() ... .distantFuture) }
                VStack(alignment: .leading, spacing: 8) {
                    Text("What did the bank do with your EMI?").textStyle(.row).foregroundStyle(Color.textPrimary)
                    SegmentedPill(options: Answer.allCases, selection: $answer, title: \.title)
                    switch answer {
                    case .keptEMI: note("It stays \(loan.emi.formatted()). The closing date moves.")
                    case .newEMI: MoneyField(label: "New EMI", hint: "It is \(loan.emi.formatted()) now.", amount: $emi)
                    case .tenure: MonthsField(label: "New tenure", hint: tenureHint, months: $months)
                    }
                }
                if let changed = try? changed(loan), changed != loan { outcome(loan, changed) }
                note("After a rate cut many banks lower the EMI. Ask them to keep it: the loan closes sooner and costs less interest.")
            }
            .onAppear { if rate == nil, !startsWithRate { rate = loan.rate(on: store.today) } }
        }
    }

    private var day: Day { from ?? store.today }

    /// Before the figure that was confirmed last, a change is in it already.
    private func earliest(_ loan: Loan) -> Day { min(loan.firstEMI ?? store.today, loan.rates.first?.from ?? store.today, store.today) }

    private var tenureHint: String {
        guard let owed = store.ledger.owed(on: loanID, store.today), let months, let rate, let emi = Loan.emi(toClose: owed, in: months, rate: rate) else { return "How many months the bank says are left." }
        return "That makes the EMI about \(emi.formatted()). If your bank says something else, choose Changed it."
    }

    private func outcome(_ loan: Loan, _ changed: Loan) -> some View {
        let change = LoanChange(emi: changed.emi, rate: rate.map { LoanRate(from: day, hundredths: $0) })
        let now = store.loanFuture(loanID), then = store.loanFuture(loanID, change)
        return VStack(alignment: .leading, spacing: 12) {
            if then == .never { RedNote(title: "It would never close", detail: "This EMI doesn't cover the interest.") }
            LoanComparison(now: now, then: then, title: "After", emis: (loan.emi, changed.emi))
        }
    }

    private func note(_ text: String) -> some View { Text(text).textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14) }

    /// The loan as it would be saved.
    private func changed(_ loan: Loan) throws -> Loan {
        guard let rate else { throw LoanProblem.rateMissing }
        var changed = loan
        if loan.rate(on: day) != rate { changed.setRate(LoanRate(from: day, hundredths: rate)) }
        switch answer {
        case .keptEMI: break
        case .newEMI:
            guard let emi else { throw LoanProblem.emiMissing }
            changed.emi = emi
        case .tenure:
            guard let months, months > 0, let owed = store.ledger.owed(on: loanID, store.today), let emi = Loan.emi(toClose: owed, in: months, rate: rate) else { throw LoanProblem.tenureMissing }
            changed.emi = emi
            (changed.bankMonths, changed.bankMonthsOn) = (months, store.today)
        }
        // What the bank said before the change isn't right any more.
        if answer != .tenure, changed != loan { (changed.bankMonths, changed.bankMonthsOn) = (nil, nil) }
        return try changed.checked()
    }

    private func save(_ loan: Loan) throws {
        let changed = try changed(loan), undo = store.undo(ofLoan: loanID)
        guard changed != loan else { return }
        try store.save(changed)
        router.say(store.loanFuture(loanID)?.outlook.map { "Saved. Closes in \($0.closes.monthTitle)" } ?? "Saved") { [store, router] in router.attempt { try store.send(undo) } }
    }
}
