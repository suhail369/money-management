import MoneyCore
import SwiftUI

/// The kinds of entry as boxes side by side. The chosen one is outlined.
struct KindTabs: View {
    let kinds: [EntryKind]
    @Binding var selection: EntryKind

    var body: some View {
        HStack(spacing: 8) {
            ForEach(kinds, id: \.self) { kind in
                let isSelected = kind == selection, shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                Button { selection = kind } label: {
                    Text(kind.title)
                        .textStyle(.label)
                        .fontWeight(isSelected ? .semibold : .medium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(isSelected ? Color.accentText : .textSecondary)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(isSelected ? Color.accentText.opacity(0.08) : .card, in: shape)
                        .overlay(shape.strokeBorder(isSelected ? Color.accentText : .cardBorder, lineWidth: isSelected ? 1.5 : 1))
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        // Beyond this the names no longer fit side by side.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// One line of the entry form: its name small on the left, and what was chosen large beside it, on a line that is purple while it is being filled in.
struct FormLine<Value: View, Extra: View>: View {
    let label: String
    /// What VoiceOver says for the value.
    var spoken = ""
    var isActive = false
    /// The last one of a group only gets its line while it is being filled in.
    var isLast = false
    /// Smaller text below the value.
    var detail: String?
    var isProblem = false
    /// Nil when the value is a text field, which takes taps itself.
    var action: (() -> Void)?
    @ViewBuilder let value: Value
    @ViewBuilder let extra: Extra

    @Environment(\.dynamicTypeSize) private var typeSize
    /// Close to the names, so each one reads together with its value. Only the longest name gets a little smaller for it.
    @ScaledMetric(relativeTo: .footnote) private var labelWidth: CGFloat = 62
    private let labelGap: CGFloat = 8
    private var isStacked: Bool { typeSize.isAccessibilitySize }
    private var indent: CGFloat { isStacked ? 0 : labelWidth + labelGap }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if let action {
                    Button(action: action) { line }
                        .buttonStyle(.plain)
                        .accessibilityLabel(spoken.isEmpty ? label : "\(label), \(spoken)")
                        .accessibilityAddTraits(isActive ? .isSelected : [])
                } else {
                    line
                }
                extra
            }
            if let detail {
                Text(detail).textStyle(.label).foregroundStyle(isProblem ? Color.danger : .textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { action?() }
                    .padding(.leading, indent)
                    .padding(.top, -12)
                    .padding(.bottom, 14)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(isActive ? Color.accentText : isLast ? .clear : .cardBorder).frame(height: isActive ? 2 : 1).padding(.leading, indent)
        }
    }

    private var line: some View {
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: labelGap))
        return layout {
            Text(label).textStyle(.label).foregroundStyle(isActive ? Color.accentText : .textSecondary)
                .lineLimit(isStacked ? nil : 1).minimumScaleFactor(0.85)
                .frame(width: isStacked ? nil : labelWidth, alignment: .leading)
            value.textStyle(.field).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, isStacked ? 14 : 10)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
    }
}

extension FormLine where Extra == EmptyView {
    init(label: String, spoken: String = "", isActive: Bool = false, detail: String? = nil, action: (() -> Void)? = nil, @ViewBuilder value: () -> Value) {
        self.init(label: label, spoken: spoken, isActive: isActive, detail: detail, action: action, value: value) { EmptyView() }
    }
}

/// What was chosen on a line, or a quiet hint while nothing is.
struct LineValue: View {
    let text: String?
    let hint: String
    /// Takes the place of the text where that needs a second line.
    var shorter: String?

    var body: some View {
        if let shorter {
            ViewThatFits(in: .horizontal) { line(text); line(shorter) }
        } else {
            line(text)
        }
    }

    private func line(_ text: String?) -> some View {
        Text(text ?? hint).fontWeight(text == nil ? .regular : .medium).foregroundStyle(text == nil ? Color.textLargeMuted : .textPrimary)
            .lineLimit(2).multilineTextAlignment(.leading)
    }
}

/// Something more a line can have, such as a repeat beside the date.
struct LineButton: View {
    let symbol: String
    let title: String
    var isChosen = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).imageScale(.small)
                Text(title).lineLimit(1)
            }
            .textStyle(.label)
            .fontWeight(.medium)
            .foregroundStyle(isChosen ? Color.accentText : .textSecondary)
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .frame(minHeight: 36)
            .background(isChosen ? Color.accentText.opacity(0.1) : .track, in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

/// The amount as it is typed, with a cursor while the keypad is for it.
struct TypedAmount: View {
    let calculator: Calculator
    let isActive: Bool

    var body: some View {
        HStack(spacing: 3) {
            Text("₹\(calculator.display)")
                .textStyle(.amount)
                .foregroundStyle(calculator.isEmpty ? Color.textLargeMuted : .textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if isActive { Capsule().fill(Color.accentText).frame(width: 2, height: 32) }
        }
        .frame(minHeight: 38)
    }
}
