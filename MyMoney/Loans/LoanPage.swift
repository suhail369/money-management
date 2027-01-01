import MoneyCore
import MoneyStorage
import SwiftUI

/// One loan with its rate and EMI: when it closes, what it still costs, and what pays it off.
struct LoanPage: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ReminderPlanner.self) private var reminders
    let loanID: UUID

    var body: some View {
        if let account = store.ledger.account(loanID), let loan = store.ledger.loan(loanID) {
            let future = store.loanFuture(loanID)
            DetailPage(title: account.name, target: .account(loanID), accountIDs: [loanID], onEdit: { router.sheet = .loan(store.loanForm(loanID)) }) {
                overview(loan, future)
                warnings(loan, future)
                ButtonPair {
                    if future != .paidOff { Button("Calculator") { router.path.append(.loanCalculator(loanID)) }.buttonStyle(.pill()) }
                    Button("Update amount") { router.sheet = .confirm(.account(loanID)) }.buttonStyle(.pill(.secondary))
                }
                if future != .paidOff || !loan.history.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        if future != .paidOff {
                            ChoiceRow(title: "Rate, EMI or tenure changed", detail: "See the new closing date", symbol: "percent", color: .iconViolet) { router.sheet = .changeLoan(loanID) }
                            ChoiceRow(title: "Year by year", detail: "Interest and loan paid off", symbol: "chart.bar.fill", color: .iconBlue) { router.path.append(.loanYears(loanID)) }
                        }
                        if let first = loan.history.first {
                            ChoiceRow(title: "Loan history", detail: "Payments, interest and rates since \(first.day.monthTitle)", symbol: "clock.arrow.circlepath", color: .iconGreen) { router.path.append(.loanHistory(loanID)) }
                        }
                        if future != .paidOff, !reminders.settings.loans, store.ledger.emiRule(of: loanID) != nil { reminderOffer }
                    }
                }
                payments(loan, isPaidOff: future == .paidOff)
            }
        }
    }

    // MARK: Figures

    private func overview(_ loan: Loan, _ future: LoanFuture?) -> some View {
        let owed = store.ledger.owed(on: loanID, store.today)
        return VStack(alignment: .leading, spacing: 2) {
            Text((owed ?? .zero) < .zero ? "You paid too much" : "You owe").textStyle(.body).foregroundStyle(Color.textSecondary)
            if let owed {
                AmountText(amount: owed < .zero ? -owed : owed)
                TickBar(fraction: loan.paidOff(owed: owed), color: .accentText).padding(.vertical, 10)
                VStack(spacing: 6) {
                    DetailLine(title: "Paid off", value: "\(Int(loan.paidOff(owed: owed) * 100))% of \(loan.disbursed.formatted())")
                    if let future, future != .paidOff {
                        DetailLine(title: "Closes in", value: future.closesText, color: future == .never ? .danger : .textPrimary)
                        if let outlook = future.outlook {
                            DetailLine(title: "EMIs left", value: "\(outlook.emisLeft)")
                            DetailLine(title: "Interest still to pay", value: future.interestText)
                        }
                    }
                    DetailLine(title: "Interest rate", value: Loan.text(ofRate: loan.rate(on: store.today)))
                    ForEach(loan.rates.filter { $0.from > store.today }, id: \.from) { DetailLine(title: "From \(store.text(ofComing: $0.from))", value: Loan.text(ofRate: $0.hundredths)) }
                    DetailLine(title: "EMI", value: "\(loan.emi.formatted()) on the \(loan.emiDay.ordinal)")
                }
                if let note = tenureNote(loan, future) { Text(note).textStyle(.label).foregroundStyle(Color.textSecondary).padding(.top, 8) }
            }
            Text(store.confirmedLabel(.account(loanID)) ?? "Not set yet").textStyle(.label).foregroundStyle(Color.textSecondary).padding(.top, 8)
        }
    }

    /// Banks often go on counting the months of the first plan, so their number can look wrong.
    private func tenureNote(_ loan: Loan, _ future: LoanFuture?) -> String? {
        guard let bank = loan.bankMonthsLeft(on: store.today), bank > 0, let left = future?.outlook?.emisLeft else { return nil }
        if abs(bank - left) <= 2 { return "Your bank says \(counted(bank, "month", "months")) too." }
        let extras = store.ledger.payments(to: loanID).contains { $0.id != loan.emiRuleID }
        let why = bank > left ? " Banks often keep counting their first plan." : ""
        return "Your bank says \(counted(bank, "month", "months")). With this EMI\(extras ? " and your extra payments" : "") it takes \(left).\(why)"
    }

    @ViewBuilder private func warnings(_ loan: Loan, _ future: LoanFuture?) -> some View {
        if future == .paidOff {
            VStack(alignment: .leading, spacing: 4) {
                Text("This loan is paid off").textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.income)
                Text("Ask your bank for a letter that says nothing is due. For a home loan, it has to return your property papers within 30 days.")
                    .textStyle(.body).foregroundStyle(Color.textPrimary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.successBackground, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        } else if future == .never {
            RedNote(title: "This loan never closes at this EMI", detail: "The payments don't cover the interest. Use the calculator to see what does, and ask your bank for a higher EMI.")
        }
        if let shortfall = store.ledger.shortfall(of: loanID, on: store.today) {
            RedNote(title: store.text(of: shortfall), detail: "Move money there in time. Banks charge for an EMI that fails.")
        }
    }

    private var reminderOffer: some View {
        ChoiceRow(title: "Remind me when money is short", detail: "3 days before the EMI, and the day before", symbol: "bell.fill", color: .iconOrange) {
            withAnimation(.snappy) { reminders.settings.loans = true }
            Task {
                await reminders.askPermission()
                if reminders.isRefused { router.path.append(.reminders) } else { router.say("You'll hear when money is short for an EMI") }
            }
        }
    }

    // MARK: Payments

    private func payments(_ loan: Loan, isPaidOff: Bool) -> some View {
        let rules = store.ledger.payments(to: loanID)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Payments").textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button { router.sheet = .loanPayment(store.ledger.loanPayment(to: loanID, categories: store.categories, on: store.today)) } label: {
                    Label("Add", systemImage: "plus").labelStyle(.titleAndIcon).textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.accentText)
                        .padding(.leading, 12).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add a payment")
            }
            .padding(.vertical, -10)
            LazyVStack(spacing: 0) {
                if !isPaidOff, store.ledger.emiRule(of: loanID) == nil { emiByHand(loan) }
                ForEach(rules) { rule in
                    Button { router.openedRepeat = rule } label: {
                        EntryRow(icon: store.icon(of: rule.entry), title: store.title(of: rule.entry), subtitle: isPaidOff ? "Stopped, the loan is paid off" : store.shortText(of: rule),
                                 amount: rule.nextAmount, kind: .expense, subtitleLines: rule.last == nil ? 1 : 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows more, to change or stop it")
                }
            }
            if rules.isEmpty, isPaidOff { Text("Nothing is paid by itself.").textStyle(.body).foregroundStyle(Color.textSecondary).padding(.top, 8) }
        }
    }

    /// The user adds each EMI, and can start from here.
    private func emiByHand(_ loan: Loan) -> some View {
        Button {
            var draft = store.ledger.loanPayment(to: loanID, categories: store.categories, on: store.today)
            (draft.amount, draft.frequency, draft.note) = (loan.emi, nil, "\(store.ledger.account(loanID)?.name ?? "Loan") EMI")
            router.sheet = .loanPayment(draft)
        } label: {
            EntryRow(icon: .symbol("calendar", .iconOrange), title: "EMI", subtitle: "You add it yourself, next \(store.ledger.nextEMI(of: loan, after: store.today).shortDate)", amount: loan.emi, kind: .expense)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Adds this EMI")
    }
}
