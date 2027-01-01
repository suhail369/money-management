import MoneyCore
import SwiftUI

/// An emoji, or a letter when there is none, on a quiet circle.
struct EmojiTile: View {
    let text: String
    var side = Metrics.rowIcon

    var body: some View {
        Text(text)
            .font(.system(size: side * 0.48, weight: .semibold))
            .foregroundStyle(Color.textPrimary)
            .frame(width: side, height: side)
            .background(Color.track, in: Circle())
            .accessibilityHidden(true)
    }
}

struct EntryRow: View {
    enum Icon {
        case symbol(String, Color)
        case emoji(String)
    }

    @Environment(\.typedSearch) private var typed
    @Environment(\.dynamicTypeSize) private var typeSize
    let icon: Icon
    let title: String
    let subtitle: String
    /// Nil when there is none to show.
    let amount: Money?
    let kind: EntryKind
    /// Adds a small sign after the title.
    var repeats = false
    /// More for one whose end must not be cut off.
    var subtitleLines = 1

    var body: some View {
        HStack(spacing: 12) {
            switch icon {
            case .symbol(let symbol, let color): IconTile(symbol: symbol, color: color, shape: .round)
            case .emoji(let emoji): EmojiTile(text: emoji)
            }
            // Very large text needs the whole width, so the amount goes below.
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) { name.lineLimit(3); detail.lineLimit(3); figure }
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 2) { name.lineLimit(1); detail.lineLimit(subtitleLines).multilineTextAlignment(.leading) }
                Spacer(minLength: 8)
                figure.layoutPriority(1)
            }
        }
        // Keeps rows apart when large text makes them taller than the usual height.
        .padding(.vertical, 6)
        .frame(minHeight: Metrics.rowHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var figure: some View {
        if let amount { EntryAmount(amount: amount, kind: kind) }
    }

    private var name: some View {
        Text("\(Text(AttributedString(title, marking: typed.matches(in: title))))\(RepeatSign.text(repeats))").textStyle(.row).foregroundStyle(Color.textPrimary)
            .accessibilityLabel(repeats ? "\(title), repeats" : title)
    }

    private var detail: some View { Text(subtitle).textStyle(.label).foregroundStyle(Color.textSecondary) }
}

/// The small sign after the name of an entry that repeats.
enum RepeatSign {
    static func text(_ isShown: Bool) -> Text {
        isShown ? Text(" \(Image(systemName: "repeat"))").font(.caption2.weight(.semibold)).foregroundStyle(Color.textSecondary) : Text("")
    }
}

/// Money in is green with a plus, spending is plain, and a transfer is grey.
struct EntryAmount: View {
    let amount: Money
    let kind: EntryKind

    var body: some View {
        Text(text).textStyle(.row).foregroundStyle(color).lineLimit(1)
    }

    private var text: String {
        switch kind {
        case .income, .refund: "+\(amount.formatted())"
        case .expense, .transfer: amount.formatted()
        }
    }

    private var color: Color {
        switch kind {
        case .income, .refund: .income
        case .expense: .textPrimary
        case .transfer: .textSecondary
        }
    }
}

/// Past notes that match what is being typed, with the matching letters in bold.
struct NoteSuggestionList: View {
    let suggestions: [NoteSuggestion]
    let onPick: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(suggestions, id: \.text) { suggestion in
                Button { onPick(suggestion.text) } label: {
                    Text(AttributedString(suggestion.text, marking: suggestion.matches))
                        .textStyle(.body)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(suggestion.text)
                .accessibilityHint("Fills the note")
                if suggestion != suggestions.last { DashedLine() }
            }
        }
    }
}

extension AttributedString {
    /// With these parts in bold purple, because they match what was typed.
    init(_ text: String, marking matches: [Range<String.Index>]) {
        self.init(text)
        for match in matches {
            guard let range = Range(match, in: self) else { continue }
            self[range].foregroundColor = .accentText
            self[range].inlinePresentationIntent = .stronglyEmphasized
        }
    }
}

struct DashedLine: View {
    var body: some View {
        Line().stroke(Color.cardBorder, style: StrokeStyle(lineWidth: 1, dash: [5, 4])).frame(height: 1).accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: 0, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }
}

/// A label and its value on one line, in a floating sheet.
struct DetailLine: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let value: String
    var color = Color.textPrimary

    var body: some View {
        Group {
            // Side by side, very large text would break an amount in the middle.
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).foregroundStyle(Color.textSecondary)
                    Text(value).foregroundStyle(color)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).foregroundStyle(Color.textSecondary)
                    Spacer(minLength: 16)
                    Text(value).foregroundStyle(color).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .textStyle(.body)
        .accessibilityElement(children: .combine)
    }
}

/// Something that needs attention now. With a sign and words, because not everyone sees the colour.
struct RedNote: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.semibold)
                if let detail { Text(detail) }
            }
        }
        .textStyle(.body)
        .foregroundStyle(Color.danger)
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.dangerBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(Color.textLargeMuted)
                .frame(width: 76, height: 48)
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.tick, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                .padding(.bottom, 10)
                .accessibilityHidden(true)
            Text(title).textStyle(.row).fontWeight(.semibold).foregroundStyle(Color.textPrimary)
            Text(message).textStyle(.label).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
            Button(buttonTitle, action: action).buttonStyle(.pill()).fixedSize().padding(.top, 12)
        }
        .frame(maxWidth: .infinity)
    }
}
