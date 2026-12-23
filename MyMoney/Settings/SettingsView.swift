import SwiftUI

struct SettingsView: View {
    @Environment(Router.self) private var router

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Settings").textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
                ChoiceRow(title: "Accounts and cards", detail: "Edit, reorder, hide, share limits", symbol: "building.columns.fill", color: .iconBlue) {
                    router.path.append(.arrange)
                }
                ChoiceRow(title: "Categories", detail: "Your own names, emoji and sub-categories", symbol: "square.grid.2x2.fill", color: .iconOrange) {
                    router.path.append(.categories)
                }
                ChoiceRow(title: "Budget", detail: "What you plan to spend each month", symbol: "chart.pie.fill", color: .iconGreen) {
                    router.path.append(.budget)
                }
                #if DEBUG
                ChoiceRow(title: "Design gallery", detail: "Sample screens with invented numbers", symbol: "paintpalette.fill", color: .iconViolet) {
                    router.path.append(.gallery)
                }
                #endif
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
    }
}
