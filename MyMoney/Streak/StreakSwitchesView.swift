import MoneyCore
import MoneyStorage
import SwiftUI

/// All categories with their "ends my streak" switch on one page.
struct StreakSwitchesView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        List {
            ListIntro(text: "Spending in a category that is on ends your no-spend streak. Leave needed spending off, such as rent and food. Spending without a category always ends it.")
            ForEach(store.categories.main(.expense)) { main in
                Section {
                    row(main)
                    ForEach(store.categories.subcategories(of: main.id)) { row($0) }
                }
            }
        }
        .contentMargins(.top, 4, for: .scrollContent)
        .listSectionSpacing(14)
        .scrollContentBackground(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("What ends your streak")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ category: MoneyCategory) -> some View {
        Toggle(isOn: Binding { category.breaksStreak } set: { isOn in
            var changed = category
            changed.breaksStreak = isOn
            router.attempt { try store.save(changed) }
        }) {
            HStack(spacing: 12) {
                CategoryIcon(category: category, side: category.parentID == nil ? 36 : 28).accessibilityHidden(true)
                Text(category.name).textStyle(category.parentID == nil ? .row : .body).foregroundStyle(Color.textPrimary)
            }
            .padding(.leading, category.parentID == nil ? 0 : 8)
        }
        .tint(.accent)
        .listRowBackground(Color.card)
    }
}
