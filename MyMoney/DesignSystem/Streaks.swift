import MoneyCore
import SwiftUI

/// Flame with the number of days, shown at the top of Home.
struct StreakChip: View {
    let report: StreakReport
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: report.isPaused ? "pause.circle.fill" : "flame.fill")
                    .foregroundStyle(report.current > 0 && !report.isPaused ? Color.flame : .textLargeMuted)
                Text("\(report.current)").foregroundStyle(Color.textPrimary).contentTransition(.numericText())
            }
            .textStyle(.row)
            .fontWeight(.semibold)
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .background(Color.card, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.cardBorder))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("No-spend streak, \(StreakReward.count(report.current))\(report.isPaused ? ", paused" : "")")
    }
}

extension StreakReward {
    /// Such as `1 week` or `14 days`.
    static func title(_ days: Int) -> String {
        switch days {
        case 7: "1 week"
        case 30: "1 month"
        case 365: "1 year"
        default: count(days)
        }
    }

    static func count(_ days: Int) -> String { days == 1 ? "1 day" : "\(days) days" }
}

extension Color {
    /// Orange that white text can be read on.
    fileprivate static let flameFill = Color(light: 0xC94F0C, dark: 0xC94F0C)
}

/// The number of days, large.
struct StreakHero: View {
    let report: StreakReport

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "flame.fill")
                .font(.system(size: 64))
                .foregroundStyle(report.current > 0 && !report.isPaused ? AnyShapeStyle(Color.flame.gradient) : AnyShapeStyle(Color.tick))
                .accessibilityHidden(true)
            Text("\(report.current)").textStyle(.bigNumber).foregroundStyle(Color.textPrimary).contentTransition(.numericText())
            Text(report.current == 1 ? "no-spend day" : "no-spend days in a row").textStyle(.title).foregroundStyle(Color.textPrimary)
            Text(message).textStyle(.label).foregroundStyle(report.isPaused ? Color.warning : .textSecondary).padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var message: String {
        if report.isPaused { return "Paused until you answer the days below" }
        if report.current == 0 { return report.best > 0 ? "A new streak starts with your next no-spend day" : "It starts with your first no-spend day" }
        guard let days = report.daysToNextReward, let next = report.nextReward else { return "You have every reward" }
        return "\(days) more to reach \(StreakReward.title(next))"
    }
}

struct NextReward: View {
    let report: StreakReport

    var body: some View {
        if let next = report.nextReward {
            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack { title(next); Spacer(minLength: 8); progress(next) }
                    VStack(alignment: .leading, spacing: 2) { title(next); progress(next) }
                }
                TickBar(fraction: Double(report.current) / Double(next), color: .flame)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            .accessibilityElement(children: .combine)
        }
    }

    private func title(_ next: Int) -> some View {
        Text("Next reward: \(StreakReward.title(next))").textStyle(.row).foregroundStyle(Color.textPrimary)
    }

    private func progress(_ next: Int) -> some View {
        Text("\(report.current) of \(next) days").textStyle(.label).foregroundStyle(Color.textSecondary)
    }
}

/// The days of one month, with arrows back to where counting began.
struct StreakCalendar: View {
    let report: StreakReport
    let today: Day
    @State private var chosen: Month?

    private var month: Month { chosen ?? today.inMonth }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                ArrowButton(symbol: "chevron.left", label: "Previous month", isEnabled: month > report.startDay.inMonth) { chosen = month.previous }
                Spacer()
                Text(month.title).textStyle(.row).foregroundStyle(Color.textPrimary).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Spacer()
                ArrowButton(symbol: "chevron.right", label: "Next month", isEnabled: month < today.inMonth) { chosen = month.next }
            }
            StreakMonth(month: month, report: report, today: today)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { keys }
                VStack(alignment: .leading, spacing: 6) { keys }
            }
            .accessibilityHidden(true)
        }
        .card()
    }

    @ViewBuilder private var keys: some View {
        key("No spend") { Circle().fill(Color.flameFill) }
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

struct RewardGrid: View {
    let report: StreakReport

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Rewards").textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if report.best > 0 { Text("Best: \(StreakReward.count(report.best))").textStyle(.label).foregroundStyle(Color.textSecondary) }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 16) {
                ForEach(StreakReward.milestones, id: \.self) { RewardBadge(days: $0, isEarned: report.earned.contains($0)) }
            }
        }
    }
}

/// One month of no-spend days.
struct StreakMonth: View {
    let month: Month
    let report: StreakReport
    let today: Day

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            // One list, because a grid drops cells whose IDs repeat across lists.
            ForEach(cells, id: \.self) { cell in
                switch cell {
                case .letter(_, let letter):
                    Text(letter).textStyle(.caption).foregroundStyle(Color.textSecondary).accessibilityHidden(true)
                case .blank: Color.clear.frame(height: 34)
                case .day(let day): self.cell(day)
                }
            }
        }
        // Larger numbers wouldn't fit seven to a row.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private enum Cell: Hashable { case letter(Int, String), blank(Int), day(Day) }

    private var cells: [Cell] {
        ["M", "T", "W", "T", "F", "S", "S"].enumerated().map { .letter($0.offset, $0.element) }
            + (1..<month.firstDay.weekday).map { .blank($0) }
            + (1...month.dayCount).map { .day(Day(month.year, month.month, $0)) }
    }

    private func cell(_ day: Day) -> some View {
        let state = report.state(of: day)
        return Text("\(day.day)")
            .textStyle(.label)
            .fontWeight(state == .noSpend ? .semibold : .regular)
            .foregroundStyle(state == .noSpend ? .white : state == .outside ? Color.textLargeMuted : .textPrimary)
            .minimumScaleFactor(0.6)
            .frame(width: 34, height: 34)
            .background {
                switch state {
                case .noSpend: Circle().fill(Color.flameFill)
                case .spent: Circle().fill(Color.tick)
                case .unanswered: Circle().strokeBorder(Color.textLargeMuted, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                case .outside: Color.clear
                }
            }
            .overlay { if day == today { Circle().strokeBorder(Color.textPrimary, lineWidth: 1.5).padding(-3) } }
            .accessibilityLabel("\(day.day), \(name(state))")
    }

    private func name(_ state: StreakReport.DayState) -> String {
        switch state {
        case .noSpend: "no spend"
        case .spent: "spent"
        case .unanswered: "not answered"
        case .outside: "not counted"
        }
    }
}

struct RewardBadge: View {
    let days: Int
    let isEarned: Bool

    var body: some View {
        let isMajor = StreakReward.major.contains(days)
        VStack(spacing: 6) {
            Image(systemName: isEarned ? (isMajor ? "trophy.fill" : "flame.fill") : "lock.fill")
                .font(.system(size: isEarned ? 22 : 15, weight: .semibold))
                .foregroundStyle(isEarned ? .white : Color.textLargeMuted)
                .frame(width: 56, height: 56)
                .background {
                    if isEarned {
                        Circle().fill(isMajor ? Color.accent : .flameFill)
                    } else {
                        Circle().strokeBorder(Color.tick, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    }
                }
            Text(title).textStyle(.caption).foregroundStyle(isEarned ? Color.textPrimary : .textSecondary)
                .lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(isEarned ? "earned" : "locked")")
    }

    private var title: String { StreakReward.title(days) }
}

extension View {
    /// Covers the screen while `days` holds a reward.
    func celebration(_ days: Binding<Int?>) -> some View {
        fullScreenCover(isPresented: Binding { days.wrappedValue != nil } set: { if !$0 { days.wrappedValue = nil } }) {
            if let reward = days.wrappedValue { RewardCelebration(days: reward) { days.wrappedValue = nil } }
        }
    }
}

/// Full-screen celebration when a reward is reached.
private struct RewardCelebration: View {
    let days: Int
    let onDone: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var hasLanded = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [.accent, Color(light: 0x8E6CFF, dark: 0x2A1478), .appBackground], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            if !reduceMotion {
                TimelineView(.animation) { timeline in
                    Canvas { context, size in confetti(context, size, timeline.date.timeIntervalSince(start)) }
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
            }
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "trophy.fill")
                    .font(.system(size: 76))
                    .foregroundStyle(.white)
                    .scaleEffect(hasLanded || reduceMotion ? 1 : 0.3)
                    .accessibilityHidden(true)
                Text(headline).textStyle(.bigNumber).foregroundStyle(.white).minimumScaleFactor(0.5).lineLimit(1)
                Text("\(days) no-spend days in a row").textStyle(.title).foregroundStyle(.white).multilineTextAlignment(.center)
                Spacer()
                Spacer()
                Button("Keep going", action: onDone).buttonStyle(.pill())
            }
            .padding(Metrics.margin)
        }
        .onAppear { withAnimation(.spring(duration: 0.6, bounce: 0.5)) { hasLanded = true } }
        .sensoryFeedback(.success, trigger: hasLanded)
        .accessibilityAddTraits(.isModal)
    }

    private var headline: String {
        switch days {
        case 7: "One week!"
        case 30: "One month!"
        case 365: "One year!"
        default: "\(days) days!"
        }
    }

    private func confetti(_ context: GraphicsContext, _ size: CGSize, _ time: TimeInterval) {
        let colors: [Color] = [.white, .iconOrange, .iconBlue, .iconGreen]
        for index in 0..<80 {
            // Fixed for each piece, so it doesn't jump between frames.
            func random(_ salt: Double) -> Double {
                let value = sin(Double(index) * 12.9898 + salt * 78.233) * 43_758.5453
                return value - value.rounded(.down)
            }
            let phase = random(3) * 2 * .pi
            let x = random(0)
            let y = time * (0.16 + random(1) * 0.2) - random(2) * 0.7
            guard y > -0.05, y < 1.05 else { continue }
            var piece = context
            piece.translateBy(x: (x + sin(time * 2 + phase) * 0.02) * size.width, y: y * size.height)
            piece.rotate(by: .radians(time * 3 + phase))
            piece.opacity = 1 - y * 0.8
            piece.fill(Path(roundedRect: CGRect(x: -4, y: -6, width: 8, height: 12), cornerRadius: 2), with: .color(colors[index % 4]))
        }
    }
}
