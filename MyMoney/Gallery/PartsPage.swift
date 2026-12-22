import MoneyCore
import SwiftUI

struct PartsPage: View {
    @State private var showsSheet = false
    @State private var period = "1M"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                part("Buttons") {
                    Button("Save") {}.buttonStyle(.pill())
                    Button("Save and add another") {}.buttonStyle(.pill(.secondary))
                    Button("Delete entry") {}.buttonStyle(.pill(.danger))
                    Button("Enter an amount") {}.buttonStyle(.pill(.blocked))
                    Button("Open a sheet") { showsSheet = true }.buttonStyle(.pill(.secondary))
                }
                part("Period") {
                    SegmentedPill(options: ["1D", "1W", "1M", "6M", "1Y"], selection: $period) { $0 }
                }
                part("Budget levels") {
                    ForEach([20_000, 65_000, 75_200, 86_000], id: \.self) { spent in
                        if let report = BudgetReport(budget: Money(rupees: 80_000), spent: Money(rupees: Int64(spent)), today: Day(2026, 12, 23)) {
                            BudgetCard(title: "December budget", report: report)
                        }
                    }
                }
                part("Balance not set yet") {
                    AccountCard(name: "New Bank", symbol: "building.columns.fill", color: .iconBlue, balance: nil)
                }
                part("Entries") {
                    VStack(spacing: 0) {
                        EntryRow(symbol: "fork.knife", color: .iconOrange, title: "Butter Chicken", subtitle: "Food, Main Bank", amount: Money(rupees: 640), kind: .expense)
                        EntryRow(symbol: "banknote.fill", color: .iconGreen, title: "Salary", subtitle: "Income, Main Bank", amount: Money(rupees: 110_000), kind: .income)
                        EntryRow(symbol: "arrow.uturn.backward", color: .iconViolet, title: "Returned shoes", subtitle: "Shopping, Travel Card", amount: Money(rupees: 2_499, paise: 50), kind: .refund)
                        EntryRow(symbol: "arrow.left.arrow.right", color: .iconBlack, title: "Card bill paid", subtitle: "Main Bank to Travel Card", amount: Money(rupees: 12_000), kind: .transfer)
                    }
                }
                part("Message") { StatusPill(message: "Saved", actionTitle: "Undo") }
                part("Nothing here yet") {
                    EmptyState(symbol: "list.bullet", title: "No entries yet", message: "Your spends will show here, newest first.", buttonTitle: "Add an expense") {}
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .floatingSheet(isPresented: $showsSheet) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Butter Chicken").textStyle(.title).foregroundStyle(Color.textPrimary)
                AmountText(amount: Money(rupees: 640))
                Text("Food, Main Bank").textStyle(.body).foregroundStyle(Color.textSecondary)
                Button("Edit") { showsSheet = false }.buttonStyle(.pill())
                Button("Delete") { showsSheet = false }.buttonStyle(.pill(.blocked))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func part(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
            content()
        }
    }
}
