import SwiftUI

/// The parts of a total as a ring. Whatever stands next to it names the colours, so it is left out for VoiceOver.
struct SplitRing<Center: View>: View {
    /// Shares from 0 to 1, together 1.
    let slices: [(share: Double, color: Color)]
    var diameter: CGFloat = 206
    var width: CGFloat = 26
    @ViewBuilder let center: Center

    var body: some View {
        let ends = slices.reduce(into: [0.0]) { $0.append($0.last! + $1.share) }
        // Two points of space between slices. One that is thinner than that still shows as a line.
        let gap = slices.count > 1 ? 2 / (Double.pi * (diameter - width)) : 0
        ZStack {
            if slices.isEmpty { Circle().strokeBorder(Color.track, lineWidth: width) }
            ForEach(slices.indices, id: \.self) { index in
                Circle().inset(by: width / 2)
                    .trim(from: ends[index], to: max(ends[index + 1] - gap, ends[index] + 0.003))
                    .stroke(slices[index].color, lineWidth: width)
                    .rotationEffect(.degrees(-90))
            }
            .accessibilityHidden(true)
            center.padding(.horizontal, width + 12)
        }
        .frame(width: diameter, height: diameter)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Amounts next to each other over time. Tapping one chooses it.
struct ColumnChart<ID: Hashable>: View {
    struct Column: Identifiable {
        let id: ID
        /// Never below zero.
        let height: Double
        /// Such as `D`, and `2026` under the first one of a year.
        let label: String
        var group = ""
        let spoken: String
    }

    let columns: [Column]
    let chosen: ID
    let onPick: (ID) -> Void

    var body: some View {
        let highest = max(columns.map(\.height).max() ?? 0, 1)
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(columns.enumerated()), id: \.element.id) { index, column in
                let isChosen = column.id == chosen
                Button { onPick(column.id) } label: {
                    VStack(spacing: 0) {
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4, style: .continuous)
                            .fill(isChosen ? Color.accentText : .chartRest)
                            .frame(maxWidth: 18)
                            .frame(height: max(column.height / highest * 92, 2))
                            .frame(height: 92, alignment: .bottom)
                            .padding(.horizontal, 3)
                        Text(column.label).fontWeight(isChosen ? .semibold : .regular)
                            .foregroundStyle(isChosen ? Color.textPrimary : .textSecondary).padding(.top, 6)
                        Text(index == 0 || columns[index - 1].group != column.group ? column.group : " ").foregroundStyle(Color.textSecondary)
                    }
                    .font(.system(size: 11).monospacedDigit())
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(column.spoken)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
    }
}

extension Color {
    /// Told apart by colour-blind people in this order. The first is the biggest part.
    static let chart = [Color(light: 0x5227E7, dark: 0x8468F5), Color(light: 0xEB6834, dark: 0xD9692F), Color(light: 0x1BAF7A, dark: 0x199E70),
                        Color(light: 0xEDA100, dark: 0xC98500), Color(light: 0xE87BA4, dark: 0xD55181)]
    /// Everything after those, and columns that aren't chosen.
    static let chartRest = Color(light: 0xC9C9C9, dark: 0x4A4A4A)
}
