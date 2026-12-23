import MoneyCore
import SwiftUI

struct SampleStreak: View {
    let store: SampleStore
    @State private var celebrates: Int?

    var body: some View {
        let report = store.streak
        ScrollView {
            VStack(spacing: 24) {
                StreakHero(report: report)
                NextReward(report: report)
                StreakCalendar(report: report, today: store.today)
                RewardGrid(report: report)
                Button("Preview the 1 week reward") { celebrates = 7 }.buttonStyle(.pill(.secondary))
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .celebration($celebrates)
    }
}
