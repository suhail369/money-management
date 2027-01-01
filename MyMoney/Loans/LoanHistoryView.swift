import MoneyCore
import MoneyStorage
import SwiftUI

/// Everything that happened to a loan since its first day: a financial year at a time, the newest first.
struct LoanHistoryView: View {
    @Environment(MoneyStore.self) private var store
    let loanID: UUID
    /// Nil for the newest one.
    @State private var chosen: Int?

    var body: some View {
        ScrollView {
            if let past = store.ledger.past(of: loanID, on: store.today), let year = past.years.first(where: { $0.startYear == chosen }) ?? past.years.last {
                LazyVStack(alignment: .leading, spacing: 24) {
                    overview(past)
                    if past.years.count > 1 {
                        ChipRow {
                            ForEach(past.years.reversed()) { other in
                                ChipButton(icon: nil, title: other.title, isChosen: other == year) { withAnimation(.snappy) { chosen = other.startYear } }
                                    .accessibilityAddTraits(other == year ? .isSelected : [])
                            }
                        }
                    }
                    card(year)
                    ForEach(months(of: year), id: \.month) { month, steps in
                        VStack(alignment: .leading, spacing: 4) {
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .firstTextBaseline) { title(month); Spacer(minLength: 8); left(steps.last?.owed ?? .zero) }
                                VStack(alignment: .leading, spacing: 2) { title(month); left(steps.last?.owed ?? .zero) }
                            }
                            ForEach(steps.reversed()) { LoanStepRow(step: $0) }
                        }
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 14)
            }
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Loan history")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func overview(_ past: LoanPast) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("You paid so far").textStyle(.body).foregroundStyle(Color.textSecondary)
            AmountText(amount: past.totals.paid.inWholeRupees, showsPaise: false)
            Text("Since \(past.since.monthTitle)").textStyle(.body).foregroundStyle(Color.textSecondary)
            LoanSplit(totals: past.totals).padding(.top, 10)
        }
    }

    private func card(_ year: LoanPast.Year) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack { name(year); Spacer(minLength: 8); left(year.owedAtEnd) }
                VStack(alignment: .leading, spacing: 2) { name(year); left(year.owedAtEnd) }
            }
            LoanSplit(totals: year.totals, showsPaid: true)
            if year.steps.contains(where: \.isWorkedOut) {
                Text("“Worked out” means the app calculated it. It isn't from a bank statement.").textStyle(.label).foregroundStyle(Color.textSecondary)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private func name(_ year: LoanPast.Year) -> some View { Text("April to March \(year.title)").textStyle(.row).foregroundStyle(Color.textPrimary) }

    private func title(_ month: Month) -> some View { Text(month.title).textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader) }

    private func left(_ owed: Money) -> some View {
        Text(owed > .zero ? "\(owed.inWholeRupees.formatted()) left" : "Paid off").textStyle(.label).foregroundStyle(owed > .zero ? Color.textSecondary : .income)
    }

    /// The newest first. The steps in them are still the earliest first.
    private func months(of year: LoanPast.Year) -> [(month: Month, steps: [LoanStep])] {
        Dictionary(grouping: year.steps, by: \.day.inMonth).sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }
}

/// Where the payments went: to the loan itself, and to interest and fees.
private struct LoanSplit: View {
    let totals: LoanTotals
    var showsPaid = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // When interest and fees were more than was paid, nothing came off.
            TickBar(fraction: totals.paid > .zero ? Double(max(totals.principal, .zero).paise) / Double(totals.paid.paise) : 0, color: .accentText)
            VStack(spacing: 6) {
                if showsPaid { line("You paid", totals.paid) }
                line(totals.principal.isNegative ? "Added to the loan" : "Loan paid off", totals.principal.isNegative ? -totals.principal : totals.principal)
                line("Interest", totals.interest)
                if totals.charges > .zero { line("Fees and insurance", totals.charges) }
                if totals.paidOut > .zero { line("Paid out by the bank", totals.paidOut) }
                if totals.corrected != .zero { line(totals.corrected.isNegative ? "Your bank showed less" : "Your bank showed more", totals.corrected.isNegative ? -totals.corrected : totals.corrected) }
            }
        }
    }

    private func line(_ title: String, _ amount: Money) -> some View { DetailLine(title: title, value: amount.inWholeRupees.formatted()) }
}

private struct LoanStepRow: View {
    let step: LoanStep

    var body: some View {
        switch step.what {
        case .line(let kind, let amount): row(kind.look, kind.title, amount: amount, kind: kind == .payment ? .expense : .transfer)
        case .rate(let rate, let before): row(("percent", .iconViolet), "Interest rate \(Loan.text(ofRate: rate))", "It was \(Loan.text(ofRate: before))")
        case .corrected(let change): row(("building.columns.fill", .iconBlue), "Your bank's figure", "\((change.isNegative ? -change : change).formatted()) \(change.isNegative ? "less" : "more") than the app")
        }
    }

    private func row(_ look: (symbol: String, color: Color), _ title: String, _ more: String? = nil, amount: Money? = nil, kind: EntryKind = .expense) -> some View {
        let detail = step.isWorkedOut ? "Worked out" : more
        return EntryRow(icon: .symbol(look.symbol, look.color), title: title, subtitle: [step.day.shortDate, detail].compactMap { $0 }.joined(separator: " · "), amount: amount, kind: kind)
    }
}

private extension LoanLine.Kind {
    var title: String {
        switch self {
        case .paidOut: "Paid out by the bank"
        case .payment: "Payment"
        case .interest: "Interest"
        case .charge: "Fee or insurance"
        }
    }

    var look: (symbol: String, color: Color) {
        switch self {
        case .paidOut: ("building.columns.fill", .iconBlue)
        case .payment: ("arrow.up.right", .iconGreen)
        case .interest: ("plus", .iconOrange)
        case .charge: ("doc.text.fill", .iconBlack)
        }
    }
}
