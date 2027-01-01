import MoneyCore
import MoneyStorage
import SwiftUI

/// What paying more, a closing date or another rate would do to a loan. Nothing here is saved until the user goes on to a form.
struct LoanCalculator: View {
    private enum Mode: CaseIterable {
        case payMore, finishBy, rate

        var title: String {
            switch self {
            case .payMore: "Pay more"
            case .finishBy: "Finish by"
            case .rate: "Rate"
            }
        }
    }

    private static let frequencies: [Frequency?] = [.monthly, .weekly, nil, .twoWeekly, .threeMonthly, .yearly]

    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let loanID: UUID
    @State private var mode = Mode.payMore
    @State private var amount: Money?
    /// Nil for once.
    @State private var frequency: Frequency? = .monthly
    /// Nil for tomorrow.
    @State private var first: Day?
    /// By how many percent the EMI grows each January.
    @State private var rise = 0
    @State private var keepsExtras = true
    /// Nil for a year sooner than now.
    @State private var goal: Month?
    @State private var rate: Int?
    @State private var fee: Money?
    @State private var ways: [LoanWay] = []
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        ScrollView {
            if let loan = store.ledger.loan(loanID), let now = store.loanFuture(loanID), now != .paidOff {
                VStack(alignment: .leading, spacing: 24) {
                    SegmentedPill(options: Mode.allCases, selection: $mode, title: \.title)
                    switch mode {
                    case .payMore: payMore(now)
                    case .finishBy: finishBy(now)
                    case .rate: otherRate(loan, now)
                    }
                    if !ways.isEmpty { waysToSave(loan) }
                    Text("These figures are worked out from what you entered. Your bank's can differ a little. They are not financial advice.")
                        .textStyle(.label).foregroundStyle(Color.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 14)
            }
        }
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Loan calculator")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.changes) {
            let ledger = store.ledger, today = store.today, id = loanID
            ways = await Task.detached { ledger.waysToSave(on: id, today: today) }.value
        }
    }

    private var extras: [RepeatRule] { store.ledger.payments(to: loanID).filter { $0.id != Loan.emiRuleID(of: loanID) && !store.ledger.isPaused($0) } }
    private var start: Day { max(first ?? store.today, store.today.adding(days: 1)) }

    // MARK: Pay more

    @ViewBuilder private func payMore(_ now: LoanFuture) -> some View {
        let extra = amount.flatMap { $0 > .zero ? ExtraPayment($0, frequency, from: start) : nil }
        let change = LoanChange(emiRise: rise, extra: extra, dropsExtras: !keepsExtras)
        VStack(alignment: .leading, spacing: 16) {
            MoneyField(label: "I could also pay", amount: $amount)
            howOften
            FormBox {
                DateLine(title: frequency == nil ? "On" : "From", date: day, range: store.today.adding(days: 1).date() ... .distantFuture)
                DashedLine()
                MenuRow(title: "Raise the EMI each January", options: [0, 3, 5, 8, 10], selection: $rise) { $0 == 0 ? "No" : "By \($0)%" }
                if !extras.isEmpty {
                    DashedLine()
                    keepExtras
                }
            }
        }
        if change == LoanChange() {
            VStack(alignment: .leading, spacing: 12) {
                Text(ways.isEmpty ? "Type an amount to see what it changes." : "Type an amount, or tap one of the ways below.").textStyle(.body).foregroundStyle(Color.textSecondary)
                VStack(spacing: 7) {
                    DetailLine(title: "Now it closes in", value: now.closesText)
                    DetailLine(title: "Interest still to pay", value: now.interestText)
                }
                .card()
            }
        } else {
            result(now, store.loanFuture(loanID, change))
            if let extra { use(extra) }
            if rise > 0 { hint("Your bank has to raise the EMI. Ask it each year, then enter the new EMI under Rate, EMI or tenure changed.") }
        }
    }

    private var keepExtras: some View {
        Toggle(isOn: $keepsExtras) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Keep my extra payments").textStyle(.row).foregroundStyle(Color.textPrimary)
                Text(extras.map { "\($0.entry.amount.formatted()) \($0.frequency.titleInside)\(store.ending(on: $0.last))" }.formatted(.list(type: .and))).textStyle(.label).foregroundStyle(Color.textSecondary)
            }
        }
        .tint(.accent)
        .padding(.vertical, 8)
        .frame(minHeight: 48)
    }

    private var howOften: some View {
        ChipRow(shown: Self.name(frequency)) {
            ForEach(Self.frequencies, id: \.self) { option in
                ChoiceChip(title: Self.name(option), isSelected: option == frequency) { withAnimation(.snappy) { frequency = option } }.id(Self.name(option))
            }
        }
    }

    private static func name(_ frequency: Frequency?) -> String { frequency?.title ?? "Once" }

    private var day: Binding<Date> { Binding { start.date() } set: { first = Day($0) } }

    private func result(_ now: LoanFuture, _ then: LoanFuture?, fee: Money = .zero) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            LoanGain(now: now, then: then, fee: fee)
            LoanComparison(now: now, then: then, title: "With this")
        }
    }

    @ViewBuilder private func use(_ extra: ExtraPayment) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("Use this plan") {
                var draft = store.ledger.loanPayment(to: loanID, categories: store.categories, on: extra.first)
                (draft.amount, draft.frequency) = (extra.amount, extra.frequency)
                router.sheet = .loanPayment(draft)
            }
            .buttonStyle(.pill())
            hint(!keepsExtras && !extras.isEmpty ? "Opens the payment to check before you save it. The extra payments you have go on until you stop them." : "Opens the payment to check before you save it.")
        }
    }

    private func hint(_ text: String) -> some View { Text(text).textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14) }

    // MARK: Finish by

    @ViewBuilder private func finishBy(_ now: LoanFuture) -> some View {
        let thisMonth = store.today.inMonth, last = now.outlook?.closes.inMonth ?? thisMonth.adding(360)
        let wanted = min(max(goal ?? last.adding(-12), thisMonth.next), last)
        VStack(alignment: .leading, spacing: 16) {
            FormBox {
                MenuRow(title: "Month", options: Array(1...12), selection: Binding { wanted.month } set: { goal = Month(wanted.year, $0) }) { Month(2027, $0).name }
                DashedLine()
                MenuRow(title: "Year", options: Array(thisMonth.year...last.year), selection: Binding { wanted.year } set: { goal = Month($0, wanted.month) }) { "\($0)" }
            }
            howOften
            FormBox {
                DateLine(title: frequency == nil ? "Paid on" : "From", date: day, range: store.today.adding(days: 1).date() ... .distantFuture)
                if !extras.isEmpty {
                    DashedLine()
                    keepExtras
                }
            }
        }
        let needed = store.ledger.extraNeeded(toClose: loanID, by: wanted, frequency, from: start, on: store.today, dropsExtras: !keepsExtras)
        if let needed, needed > .zero {
            let extra = ExtraPayment(needed, frequency, from: start)
            VStack(alignment: .leading, spacing: 2) {
                Text("To finish by \(wanted.title), also pay").textStyle(.body).foregroundStyle(Color.textSecondary)
                AmountText(amount: needed, style: .amount, showsPaise: false)
                Text(Self.name(frequency)).textStyle(.body).foregroundStyle(Color.textPrimary)
            }
            .accessibilityElement(children: .combine)
            result(now, store.loanFuture(loanID, LoanChange(extra: extra, dropsExtras: !keepsExtras)))
            use(extra)
        } else if needed == .zero {
            Text("It closes by \(wanted.title) anyway, without paying more.").textStyle(.row).foregroundStyle(Color.income)
        } else {
            Text("No payment from that day on closes it by \(wanted.title). Choose a later month, or start sooner.").textStyle(.row).foregroundStyle(Color.warning)
        }
    }

    // MARK: Rate

    @ViewBuilder private func otherRate(_ loan: Loan, _ now: LoanFuture) -> some View {
        let today = loan.rate(on: store.today), typed = rate ?? today
        VStack(alignment: .leading, spacing: 16) {
            RateField(label: "If the rate was", hint: "It is \(Loan.text(ofRate: today)) now. Try a rate change, a lower margin, or another bank.", rate: Binding { rate ?? today } set: { rate = $0 ?? 0 })
            MoneyField(label: "One-time cost (optional)", hint: "What you pay to change the rate or the bank.", amount: $fee)
        }
        if typed != today, typed > 0 {
            result(now, store.loanFuture(loanID, LoanChange(rate: LoanRate(from: store.today, hundredths: typed))), fee: fee ?? .zero)
            VStack(alignment: .leading, spacing: 8) {
                Button("My rate has changed") { router.sheet = .changeLoan(loanID, rate: typed) }.buttonStyle(.pill(.secondary))
                hint("This keeps your EMI of \(loan.emi.formatted()). With a lower EMI you save less.")
            }
        }
    }

    // MARK: Ways

    private func waysToSave(_ loan: Loan) -> some View {
        TitledSection(title: "Other ways to save") {
            VStack(spacing: 8) {
                ForEach(ways) { way in
                    ChoiceRow(title: way.kind.title, detail: "Saves \(way.saved.inWholeRupees.formatted()), \(spanText(months: way.monthsSooner)) sooner", symbol: way.kind.symbol, color: .iconGreen) { choose(way, loan) }
                        .accessibilityHint("Shows it in the calculator")
                }
            }
        }
    }

    private func choose(_ way: LoanWay, _ loan: Loan) {
        withAnimation(.snappy) {
            (mode, keepsExtras, rise, amount, frequency, first) = (.payMore, true, way.change.emiRise, way.change.extra?.amount, way.change.extra?.frequency ?? nil, way.change.extra?.first)
            // A higher EMI is the same as paying the difference with each one.
            if let emi = way.change.emi { (amount, frequency, first) = (emi - (store.ledger.emiRule(of: loanID)?.entry.amount ?? loan.emi), .monthly, store.ledger.nextEMI(of: loan, after: store.today)) }
            if way.change.emiRise > 0 { frequency = .monthly }
            position.scrollTo(edge: .top)
        }
    }
}

extension LoanWay.Kind {
    var title: String {
        switch self {
        case .extra(let amount, let frequency): frequency.map { "\(amount.formatted()) more \($0.titleInside)" } ?? "\(amount.formatted()) once, now"
        case .doubleExtras: "Double your extra payments"
        case .oneMoreEMI: "One more EMI every April"
        case .roundedEMI(let amount): "Round the EMI up to \(amount.formatted())"
        case .raisedEMI(let percent): "Raise the EMI \(percent)% every January"
        }
    }

    var symbol: String {
        switch self {
        case .extra(_, nil): "banknote"
        case .extra: "plus"
        case .doubleExtras: "multiply"
        case .oneMoreEMI: "calendar.badge.plus"
        case .roundedEMI: "arrow.up"
        case .raisedEMI: "chart.line.uptrend.xyaxis"
        }
    }
}
