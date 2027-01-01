import MoneyCore
import MoneyStorage
import SwiftUI

/// Every loan, and the loan accounts that could have a rate and EMI too.
struct LoansView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let accounts = store.loanAccounts, loans = accounts.filter { store.ledger.loan($0.id) != nil }, others = accounts.filter { store.ledger.loan($0.id) == nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if accounts.isEmpty {
                    EmptyState(symbol: "house", title: "No loans yet", message: "Add a home, car or personal loan. See when it closes, and how to pay less interest.", buttonTitle: "Add a loan", action: add)
                }
                if !loans.isEmpty {
                    VStack(spacing: 12) {
                        ForEach(loans) { loan in
                            Button { router.path.append(.account(loan.id)) } label: { LoanCard(account: loan) }.buttonStyle(.plain)
                        }
                    }
                }
                if !others.isEmpty {
                    TitledSection(title: "Without rate and EMI") {
                        VStack(spacing: 8) {
                            ForEach(others) { account in
                                ChoiceRow(title: account.name, detail: "Add its rate and EMI to see when it closes", symbol: account.group.symbol, color: account.group.color) {
                                    router.sheet = .loan(store.loanForm(account.id))
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Loans")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !accounts.isEmpty { Button("New", action: add) } }
    }

    private func add() { router.sheet = .loan(store.loanForm()) }
}
