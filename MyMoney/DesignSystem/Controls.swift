import MoneyCore
import SwiftUI

struct PillButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, danger, blocked }

    var kind: Kind = .primary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textStyle(.row)
            .fontWeight(.semibold)
            .foregroundStyle(foreground)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: Metrics.buttonHeight)
            .background(background, in: Capsule())
            .overlay { if kind == .secondary { Capsule().strokeBorder(Color.cardBorder) } }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary: .onAccent
        case .secondary: .textPrimary
        case .danger: .white
        case .blocked: .danger
        }
    }

    private var background: Color {
        switch kind {
        case .primary: .accent
        case .secondary: .appBackground
        case .danger: Color(light: 0xC93A3A, dark: 0xC93A3A)
        case .blocked: .dangerBackground
        }
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static func pill(_ kind: PillButtonStyle.Kind = .primary) -> PillButtonStyle { PillButtonStyle(kind: kind) }
}

/// Small outlined capsule used to pick a category, account or date.
struct ChipButton: View {
    let icon: String?
    let title: String
    var isChosen = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).foregroundStyle(isChosen ? Color.accentText : .textSecondary) }
                Text(title).foregroundStyle(isChosen ? Color.textPrimary : .textSecondary).lineLimit(1)
            }
            .textStyle(.label)
            .fontWeight(.medium)
            .padding(.horizontal, 13)
            .frame(minHeight: 44)
            .background(Color.card, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.cardBorder))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct SegmentedPill<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    @Namespace private var slide

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                Button {
                    withAnimation(.snappy(duration: 0.25)) { selection = option }
                } label: {
                    Text(title(option))
                        .textStyle(.label)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(option == selection ? Color.textPrimary : .textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background {
                            if option == selection {
                                Capsule().fill(Color.raised).shadow(color: .black.opacity(0.08), radius: 4, y: 1)
                                    .matchedGeometryEffect(id: "selected", in: slide)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == selection ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.track, in: Capsule())
    }
}

/// Fuse-style number pad with a calculator column.
struct Keypad: View {
    @Binding var calculator: Calculator

    private static let rows: [[Calculator.Key]] = [
        [.digit(1), .digit(2), .digit(3), .divide],
        [.digit(4), .digit(5), .digit(6), .multiply],
        [.digit(7), .digit(8), .digit(9), .subtract],
        [.point, .digit(0), .delete, .add],
    ]

    var body: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(Self.rows, id: \.self) { row in
                GridRow { ForEach(row, id: \.self, content: button) }
            }
        }
        .sensoryFeedback(.selection, trigger: calculator)
    }

    private func button(_ key: Calculator.Key) -> some View {
        Button { calculator.press(key) } label: {
            label(key)
                .font(.system(size: 24, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(KeyStyle())
        .buttonRepeatBehavior(key == .delete ? .enabled : .disabled)
        .accessibilityLabel(name(key))
    }

    @ViewBuilder private func label(_ key: Calculator.Key) -> some View {
        switch key {
        case .digit(let digit): Text("\(digit)").foregroundStyle(Color.textPrimary)
        case .point: Text(".").foregroundStyle(Color.textPrimary)
        case .delete, .clear: Image(systemName: "delete.left.fill").font(.system(size: 20)).foregroundStyle(Color.textPrimary)
        case .add: Image(systemName: "plus").foregroundStyle(Color.accentText)
        case .subtract: Image(systemName: "minus").foregroundStyle(Color.accentText)
        case .multiply: Image(systemName: "multiply").foregroundStyle(Color.accentText)
        case .divide: Image(systemName: "divide").foregroundStyle(Color.accentText)
        }
    }

    private func name(_ key: Calculator.Key) -> String {
        switch key {
        case .digit(let digit): "\(digit)"
        case .point: "Point"
        case .add: "Plus"
        case .subtract: "Minus"
        case .multiply: "Times"
        case .divide: "Divided by"
        case .delete: "Delete"
        case .clear: "Clear"
        }
    }

    private struct KeyStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .background(Color.track.opacity(configuration.isPressed ? 1 : 0), in: RoundedRectangle(cornerRadius: 16))
        }
    }
}
