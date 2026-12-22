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
            .frame(minHeight: 44)
            .background(Color.card, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.cardBorder))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(report.isPaused ? "Streak paused at \(report.current) days" : "No-spend streak, \(report.current) days")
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
                case .noSpend: Circle().fill(Color(light: 0xC94F0C, dark: 0xC94F0C))
                case .spent: Circle().fill(Color.track)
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
                        Circle().fill(isMajor ? Color.accent : Color(light: 0xC94F0C, dark: 0xC94F0C))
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

    private var title: String {
        switch days {
        case 7: "1 week"
        case 30: "1 month"
        case 365: "1 year"
        default: "\(days) days"
        }
    }
}

/// Full-screen celebration when a reward is reached.
struct RewardCelebration: View {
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
                Text("\(days) no-spend days in a row").textStyle(.title).foregroundStyle(.white)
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
