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
        case .danger: .dangerFill
        case .blocked: .dangerBackground
        }
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static func pill(_ kind: PillButtonStyle.Kind = .primary) -> PillButtonStyle { PillButtonStyle(kind: kind) }
}

/// Chips that scroll sideways to the screen's edges, inside a page with the usual side margin.
/// The row itself is that wide, so a chip half off the edge can still be tapped.
struct ChipRow<Content: View>: View {
    var margin = Metrics.margin
    /// The ID of the chip that moves into view when it is chosen from somewhere else.
    var shown: String?
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { row in
            ScrollView(.horizontal) { HStack(spacing: 8) { content } }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, margin, for: .scrollContent)
                .padding(.horizontal, -margin)
                .onChange(of: shown, initial: true) { if let shown { withAnimation(.snappy) { row.scrollTo(shown, anchor: .center) } } }
        }
    }
}

/// Small outlined capsule used to pick a category, account or date.
struct ChipButton: View {
    let icon: String?
    let title: String
    var isChosen = true
    let action: () -> Void

    var body: some View {
        Button(action: action) { ChipLabel(icon: icon, title: title, isChosen: isChosen) }.buttonStyle(.plain)
    }
}

/// How such a capsule looks, also for one that opens a menu.
struct ChipLabel: View {
    var icon: String?
    let title: String
    var isChosen = true
    var trailing: String?

    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).foregroundStyle(isChosen ? Color.accentText : .textSecondary) }
            Text(title).foregroundStyle(isChosen ? Color.textPrimary : .textSecondary).lineLimit(1)
            if let trailing { Image(systemName: trailing).imageScale(.small).foregroundStyle(Color.textSecondary) }
        }
        .textStyle(.label)
        .fontWeight(.medium)
        .padding(.horizontal, 13)
        .frame(minHeight: 44)
        .background(Color.card, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.cardBorder))
        .contentShape(Capsule())
    }
}

/// A stretch of time between two round arrows that go back and forward.
struct StepBar: View {
    let title: String
    /// Such as `month`, for VoiceOver.
    let unit: String
    let hasEarlier: Bool
    let hasLater: Bool
    /// One step back is -1.
    let onStep: (Int) -> Void

    var body: some View {
        HStack {
            RoundButton(symbol: "chevron.left", label: "Previous \(unit)", isEnabled: hasEarlier) { onStep(-1) }
            Spacer()
            Text(title).textStyle(.title).foregroundStyle(Color.textPrimary).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            Spacer()
            RoundButton(symbol: "chevron.right", label: "Next \(unit)", isEnabled: hasLater) { onStep(1) }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }
}

/// Quiet round button with a symbol, such as an arrow that steps through months.
struct RoundButton: View {
    let symbol: String
    let label: String
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isEnabled ? Color.textPrimary : .tick)
                .frame(width: 44, height: 44).background(Color.track, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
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
        // Beyond this the names no longer fit side by side, and each would shrink by a different amount.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// What was typed on the keypad, and the result when it is a sum.
struct KeypadAmount: View {
    let calculator: Calculator

    var body: some View {
        VStack(spacing: 4) {
            Text("₹\(calculator.display)")
                .textStyle(.bigNumber)
                .foregroundStyle(calculator.isEmpty ? Color.textLargeMuted : .textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            if calculator.value == nil {
                Text("Can't divide by zero").textStyle(.label).foregroundStyle(Color.danger)
            } else if calculator.hasOperator, let amount = calculator.value {
                Text("= \(amount.formatted())").textStyle(.row).foregroundStyle(Color.accentText)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Large number keys, with the calculator signs in a row above them.
struct Keypad: View {
    @Binding var calculator: Calculator
    /// Adds a key that puts the keypad away.
    var onHide: (() -> Void)?

    private static let signs: [Calculator.Key] = [.add, .subtract, .multiply, .divide]
    private static let rows: [[Calculator.Key]] = [
        [.digit(7), .digit(8), .digit(9)],
        [.digit(4), .digit(5), .digit(6)],
        [.digit(1), .digit(2), .digit(3)],
        [.point, .digit(0), .delete],
    ]

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(Self.signs, id: \.self) { button($0, fill: .accentText.opacity(0.1)) }
                if let onHide {
                    Button(action: onHide) {
                        Image(systemName: "keyboard.chevron.compact.down")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(Color.textPrimary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(KeyStyle(fill: .track))
                    .accessibilityLabel("Hide keypad")
                }
            }
            .frame(maxHeight: 46)
            ForEach(Self.rows, id: \.self) { row in
                HStack(spacing: 6) { ForEach(row, id: \.self) { button($0, fill: .track) } }
            }
        }
        // Gets lower on a small iPhone, to leave room for what is above it.
        .frame(minHeight: 246, maxHeight: 322)
        .sensoryFeedback(.selection, trigger: calculator)
    }

    private func button(_ key: Calculator.Key, fill: Color) -> some View {
        Button { calculator.press(key) } label: {
            label(key)
                .font(.system(size: 28, weight: .medium))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(KeyStyle(fill: fill))
        .buttonRepeatBehavior(key == .delete ? .enabled : .disabled)
        .accessibilityLabel(name(key))
    }

    @ViewBuilder private func label(_ key: Calculator.Key) -> some View {
        switch key {
        case .digit(let digit): Text("\(digit)").foregroundStyle(Color.textPrimary)
        case .point: Text(".").foregroundStyle(Color.textPrimary)
        case .delete, .clear: Image(systemName: "delete.left.fill").font(.system(size: 24)).foregroundStyle(Color.textPrimary)
        case .add: Image(systemName: "plus").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.accentText)
        case .subtract: Image(systemName: "minus").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.accentText)
        case .multiply: Image(systemName: "multiply").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.accentText)
        case .divide: Image(systemName: "divide").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.accentText)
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
        let fill: Color

        func makeBody(configuration: Configuration) -> some View {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            configuration.label
                .background(fill, in: shape)
                .overlay(shape.fill(Color.textPrimary.opacity(configuration.isPressed ? 0.12 : 0)))
        }
    }
}

/// Two buttons side by side, or below each other when text is very large.
struct ButtonPair<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: Content

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout { content }
    }
}

/// A line with a choice from a menu. The choice moves below the title when they don't fit side by side.
struct MenuRow<Value: Hashable>: View {
    let title: String
    let options: [Value]
    @Binding var selection: Value
    let name: (Value) -> String

    var body: some View {
        Menu {
            Picker(title, selection: $selection) { ForEach(options, id: \.self) { Text(name($0)).tag($0) } }
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { heading; Spacer(minLength: 8); choice }
                VStack(alignment: .leading, spacing: 2) { heading; choice }
            }
            .textStyle(.row)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(title), \(name(selection))")
    }

    private var heading: some View { Text(title).foregroundStyle(Color.textPrimary).multilineTextAlignment(.leading) }

    private var choice: some View {
        HStack(spacing: 6) {
            Text(name(selection))
            Image(systemName: "chevron.up.chevron.down").imageScale(.small)
        }
        .foregroundStyle(Color.accentText)
    }
}
