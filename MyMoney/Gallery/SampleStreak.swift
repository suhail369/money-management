import MoneyCore
import SwiftUI

struct SampleStreak: View {
    let store: SampleStore
    @State private var celebrates: Int?

    var body: some View {
        let report = store.streak
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 2) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(report.current > 0 ? AnyShapeStyle(Color.flame.gradient) : AnyShapeStyle(Color.tick))
                        .accessibilityHidden(true)
                    Text("\(report.current)").textStyle(.bigNumber).foregroundStyle(Color.textPrimary)
                    Text(report.current == 1 ? "no-spend day" : "no-spend days in a row").textStyle(.title).foregroundStyle(Color.textPrimary)
                    Text(message(report)).textStyle(.label).foregroundStyle(Color.textSecondary).padding(.top, 4)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

                if let next = report.nextReward {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Next reward").textStyle(.row).foregroundStyle(Color.textPrimary)
                            Spacer()
                            Text("\(report.current) of \(next) days").textStyle(.label).foregroundStyle(Color.textSecondary)
                        }
                        TickBar(fraction: Double(report.current) / Double(next), color: .flame)
                    }
                    .card()
                    .accessibilityElement(children: .combine)
                }

                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("December").textStyle(.row).foregroundStyle(Color.textPrimary)
                        Spacer()
                        Text("Best \(report.best) days").textStyle(.label).foregroundStyle(Color.textSecondary)
                    }
                    StreakMonth(month: store.today.inMonth, report: report, today: store.today)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) { keys }
                        VStack(alignment: .leading, spacing: 6) { keys }
                    }
                }
                .card()

                VStack(alignment: .leading, spacing: 14) {
                    Text("Rewards").textStyle(.title).foregroundStyle(Color.textPrimary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 16) {
                        ForEach(StreakReward.milestones, id: \.self) { days in
                            RewardBadge(days: days, isEarned: report.earned.contains(days))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button("Preview the 1 week reward") { celebrates = 7 }.buttonStyle(.pill(.secondary))
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .fullScreenCover(isPresented: Binding { celebrates != nil } set: { if !$0 { celebrates = nil } }) {
            RewardCelebration(days: celebrates ?? 7) { celebrates = nil }
        }
    }

    private func message(_ report: StreakReport) -> String {
        if report.isPaused { return "Paused. Tell us about \(report.unanswered.last?.shortTitle ?? "the missing day") to carry on." }
        if report.current == 0 { return "A new streak starts with your next no-spend day." }
        guard let days = report.daysToNextReward, let next = report.nextReward else { return "You have every reward." }
        return "\(days) more to reach \(next) days"
    }

    @ViewBuilder private var keys: some View {
        key("No spend") { Circle().fill(Color(light: 0xC94F0C, dark: 0xC94F0C)) }
        key("Spent") { Circle().fill(Color.tick) }
        key("Not answered") { Circle().strokeBorder(Color.textLargeMuted, style: StrokeStyle(lineWidth: 1.2, dash: [2, 2])) }
    }

    private func key(_ title: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(spacing: 5) {
            mark().frame(width: 12, height: 12)
            Text(title).textStyle(.caption).foregroundStyle(Color.textSecondary).lineLimit(1)
        }
    }
}
