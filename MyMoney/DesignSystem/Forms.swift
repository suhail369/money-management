import MoneyCore
import SwiftUI

/// Outlined box with a small label above whatever is edited.
struct FormField<Content: View>: View {
    let label: String
    var hint: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).textStyle(.label).foregroundStyle(Color.textSecondary)
                content.textStyle(.title).foregroundStyle(Color.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 14)
            if let hint { Text(hint).textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14) }
        }
    }
}

/// Rupee amount that groups itself the Indian way while typing. Empty means "not entered", never ₹0.
struct MoneyField: View {
    let label: String
    var hint: String?
    /// Opens the keyboard at once. For forms that ask only for this.
    var startsEditing = false
    /// Shows a minus before the amount, which itself stays above zero. The number pad has no minus key.
    var hasMinus = false
    @Binding var amount: Money?

    var body: some View {
        DecimalField(label: label, hint: hint, sign: hasMinus ? "-₹" : "₹", startsEditing: startsEditing, value: Binding { amount?.decimal } set: { amount = $0.flatMap { AmountInput($0).money } })
    }
}

/// The same for any currency, or for a rate.
struct DecimalField: View {
    let label: String
    var hint: String?
    let sign: String
    var decimals = 2
    /// What the number belongs to, such as `for US$1`.
    var after: String?
    var startsEditing = false
    @Binding var value: Decimal?

    var body: some View {
        FormField(label: label, hint: hint) {
            HStack(spacing: sign.last?.isLetter == true ? 6 : 2) {
                if !sign.isEmpty { Text(sign).foregroundStyle(value == nil ? Color.textSecondary : .textPrimary).accessibilityHidden(true) }
                AmountTextField(label: [label, after].compactMap(\.self).joined(separator: " "), decimals: decimals, startsEditing: startsEditing, value: $value)
                if let after { Text(after).textStyle(.body).foregroundStyle(Color.textSecondary).accessibilityHidden(true) }
            }
        }
    }
}

/// UIKit field, because it can regroup digits within the key press. Doing it a moment later loses fast typing.
private struct AmountTextField: UIViewRepresentable {
    let label: String
    let decimals: Int
    let startsEditing: Bool
    @Binding var value: Decimal?

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.keyboardType = .decimalPad
        field.delegate = context.coordinator
        field.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .monospacedDigitSystemFont(ofSize: AppTextStyle.title.size, weight: .semibold))
        field.adjustsFontForContentSizeCategory = true
        field.textColor = UIColor(Color.textPrimary)
        field.attributedPlaceholder = NSAttributedString(string: "0", attributes: [.foregroundColor: UIColor(Color.textSecondary)])
        field.accessibilityLabel = label
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // It can take the keyboard only once it is on screen.
        if startsEditing { Task { field.becomeFirstResponder() } }
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        (context.coordinator.value, context.coordinator.decimals) = ($value, decimals)
        field.accessibilityLabel = label
        if AmountInput(field.text ?? "", decimals: decimals).value != value { field.text = value.map { AmountInput($0, decimals: decimals).text } }
    }

    func makeCoordinator() -> Coordinator { Coordinator(value: $value, decimals: decimals) }

    @MainActor final class Coordinator: NSObject, UITextFieldDelegate {
        var value: Binding<Decimal?>
        var decimals: Int
        init(value: Binding<Decimal?>, decimals: Int) { (self.value, self.decimals) = (value, decimals) }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            let edit = AmountInput.edit(field.text ?? "", replacing: range.lowerBound..<range.upperBound, with: string, decimals: decimals)
            field.text = edit.input.text
            if let cursor = field.position(from: field.beginningOfDocument, offset: edit.cursor) {
                field.selectedTextRange = field.textRange(from: cursor, to: cursor)
            }
            value.wrappedValue = edit.input.value
            return false
        }
    }
}

/// Title, close button and scrolling content with one main button at the bottom.
struct FormSheet<Content: View>: View {
    let title: String
    let buttonTitle: String
    /// Everything the form edits. A change clears the last problem.
    let edited: [AnyHashable?]
    /// Throws when it can't save. The sheet then stays open and says why.
    let save: () throws -> Void
    @ViewBuilder let content: Content

    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: title)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding(.horizontal, Metrics.margin)
                    .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            SaveButton(title: buttonTitle, problem: $problem) { try save(); dismiss() }
        }
        .onChange(of: edited) { problem = nil }
    }
}

struct SheetHeader: View {
    let title: String
    /// One more button, before the one that closes.
    var extra: (symbol: String, label: String, action: () -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack {
            Text(title).textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
            Spacer()
            if let extra {
                Button(action: extra.action) { icon(extra.symbol, Color.accentText) }.accessibilityLabel(extra.label)
            }
            Button { dismiss() } label: { icon("xmark", Color.textSecondary) }.accessibilityLabel("Close")
        }
        .padding(.leading, Metrics.margin)
        .padding(.trailing, 14)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private func icon(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(color).frame(width: 44, height: 44).background(Color.track, in: Circle())
    }
}

/// Where words to look for are typed.
struct SearchField: View {
    let label: String
    /// Shown while it is empty, when it says more than the label.
    var prompt: String?
    @Binding var text: String
    let isTyping: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.textSecondary).accessibilityHidden(true)
            TextField(label, text: $text, prompt: Text(prompt ?? label).foregroundStyle(Color.textSecondary))
                .foregroundStyle(Color.textPrimary)
                .focused(isTyping)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = ""; isTyping.wrappedValue = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textSecondary).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear the text")
                .padding(.trailing, -12)
            }
        }
        .textStyle(.body)
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .background(Color.track, in: Capsule())
    }
}

/// Main button with room above it for the reason when saving fails.
struct SaveButton: View {
    let title: String
    var isEnabled = true
    /// Red, for something that takes a lot away.
    var isDanger = false
    @Binding var problem: String?
    /// A quieter second way to save.
    var other: (title: String, action: () throws -> Void)?
    let action: () throws -> Void
    @State private var failures = 0

    var body: some View {
        VStack(spacing: 8) {
            if let problem {
                Text(problem).textStyle(.label).foregroundStyle(Color.danger).multilineTextAlignment(.center)
            }
            HStack(spacing: 10) {
                if let other { Button(other.title) { run(other.action) }.buttonStyle(.pill(.secondary)) }
                Button(title) { run(action) }
                    .buttonStyle(.pill(isEnabled ? isDanger ? .danger : .primary : .blocked))
                    .disabled(!isEnabled)
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .sensoryFeedback(.error, trigger: failures)
    }

    private func run(_ action: () throws -> Void) {
        do {
            try action()
            problem = nil
        } catch {
            problem = error.localizedDescription
            failures += 1
            AccessibilityNotification.Announcement(error.localizedDescription).post()
        }
    }
}

/// Outlined capsule that is filled when chosen.
struct ChoiceChip: View {
    var symbol: String?
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { ChoiceChipLabel(symbol: symbol, title: title, isSelected: isSelected) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// How such a capsule looks, also for one that opens a menu.
struct ChoiceChipLabel: View {
    var symbol: String?
    let title: String
    let isSelected: Bool
    var trailing: String?

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            Text(title).lineLimit(1)
            if let trailing { Image(systemName: trailing).imageScale(.small).accessibilityHidden(true) }
        }
        .textStyle(.label)
        .fontWeight(.medium)
        .foregroundStyle(isSelected ? Color.onAccent : .textPrimary)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(isSelected ? Color.accent : .card, in: Capsule())
        .overlay { if !isSelected { Capsule().strokeBorder(Color.cardBorder) } }
        .contentShape(Capsule())
    }
}
