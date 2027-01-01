import MoneyCore
import MoneyStorage
import SwiftUI

/// What each financial year pays in interest, and what it takes off the loan.
struct LoanYears: View {
    @Environment(MoneyStore.self) private var store
    let loanID: UUID

    var body: some View {
        let outlook = store.loanFuture(loanID)?.outlook
        ScrollView {
            if let outlook {
                LazyVStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Interest still to pay").textStyle(.body).foregroundStyle(Color.textSecondary)
                        AmountText(amount: outlook.interest.inWholeRupees, showsPaise: false)
                        Text("Until \(outlook.closes.monthTitle), with the payments you make now").textStyle(.body).foregroundStyle(Color.textSecondary)
                    }
                    TitledSection(title: "From April to March") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("The purple part of each line pays off the loan. The rest is interest.").textStyle(.label).foregroundStyle(Color.textSecondary)
                            ForEach(outlook.years) { row($0, isFirst: $0 == outlook.years.first) }
                        }
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 14)
            } else {
                Text("There is no closing date with the payments you make now. The calculator shows what it takes.").textStyle(.body).foregroundStyle(Color.textSecondary).padding(Metrics.margin)
            }
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Year by year")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ year: LoanYear, isFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack { title(year, isFirst); Spacer(minLength: 8); left(year) }
                VStack(alignment: .leading, spacing: 2) { title(year, isFirst); left(year) }
            }
            // When the interest is more than was paid, nothing came off.
            TickBar(fraction: year.paid > .zero ? Double(max(year.principal, .zero).paise) / Double(year.paid.paise) : 0, color: .accentText)
            VStack(spacing: 6) {
                DetailLine(title: "Interest", value: year.interest.inWholeRupees.formatted())
                DetailLine(title: year.principal.isNegative ? "Added to the loan" : "Loan paid off", value: (year.principal.isNegative ? -year.principal : year.principal).inWholeRupees.formatted())
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private func title(_ year: LoanYear, _ isFirst: Bool) -> some View {
        Text("\(year.title)\(isFirst ? Text(", from now").foregroundStyle(Color.textSecondary) : Text(""))").textStyle(.row).foregroundStyle(Color.textPrimary)
    }

    private func left(_ year: LoanYear) -> some View {
        Text(year.owedAtEnd > .zero ? "\(year.owedAtEnd.inWholeRupees.formatted()) left" : "Paid off").textStyle(.label).foregroundStyle(year.owedAtEnd > .zero ? Color.textSecondary : .income)
    }
}
