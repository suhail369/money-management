import MoneyCore
import SwiftUI

/// Rupees in full strength, paise in grey.
struct AmountText: View {
    let amount: Money
    var style: AppTextStyle = .bigNumber
    var showsPaise = true

    var body: some View {
        Text(text)
            .textStyle(style)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .contentTransition(.numericText())
            .accessibilityLabel(amount.formatted())
    }

    private var text: AttributedString {
        let parts = amount.parts
        var whole = AttributedString("\(parts.isNegative ? "-" : "")₹\(parts.whole)")
        whole.foregroundColor = .textPrimary
        guard showsPaise else { return whole }
        var paise = AttributedString(".\(parts.fraction)")
        paise.foregroundColor = .textLargeMuted
        return whole + paise
    }
}

/// The ruler of thin ticks used for budgets and card limits.
struct TickBar: View {
    /// 0 to 1. Larger values fill the bar.
    let fraction: Double
    var color: Color = .textPrimary
    /// The ticks that aren't filled.
    var empty: Color = .tick
    /// Where today falls, for budgets.
    var marker: Double?

    var body: some View {
        Canvas { context, size in
            let count = max(2, Int(size.width / 6))
            let step = (size.width - 2) / CGFloat(count - 1)
            let filled = Int((min(max(fraction, 0), 1) * Double(count)).rounded())
            let today = marker.map { Int((min(max($0, 0), 1) * Double(count - 1)).rounded()) }
            for index in 0..<count {
                let isToday = index == today
                let height = isToday ? size.height : index < filled ? size.height * 0.7 : size.height * 0.45
                let tick = CGRect(x: CGFloat(index) * step, y: size.height - height, width: 2, height: height)
                context.fill(Path(roundedRect: tick, cornerRadius: 1),
                             with: .color(isToday ? .textPrimary : index < filled ? color : empty))
            }
        }
        .frame(height: 20)
        .accessibilityHidden(true)
    }
}

extension BudgetReport.Level {
    var title: String {
        switch self {
        case .onTrack: "On track"
        case .watch: "Watch"
        case .highAlert: "High alert"
        }
    }

    var badge: Badge.Tone {
        switch self {
        case .onTrack: .good
        case .watch: .warning
        case .highAlert: .danger
        }
    }

    var barColor: Color {
        switch self {
        case .onTrack: .accentText
        case .watch: .iconOrange
        case .highAlert: .dangerMark
        }
    }
}

struct Badge: View {
    enum Tone { case good, warning, danger, neutral }

    let text: String
    var tone: Tone = .neutral

    var body: some View {
        Text(text)
            .textStyle(.caption)
            .fontWeight(.medium)
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(background, in: Capsule())
    }

    private var foreground: Color {
        switch tone {
        case .good: .income
        case .warning: .warning
        case .danger: .danger
        case .neutral: .textSecondary
        }
    }

    private var background: Color {
        switch tone {
        case .good: .successBackground
        case .warning: .warningBackground
        case .danger: .dangerBackground
        case .neutral: .track
        }
    }
}
