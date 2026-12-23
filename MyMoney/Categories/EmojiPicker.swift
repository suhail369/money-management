import MoneyCore
import SwiftUI

/// Round tile that opens every emoji, with a few likely ones beside it for a single tap.
struct EmojiField: View {
    @Binding var emoji: String
    /// Shown faintly when nothing is chosen, such as the parent's emoji.
    var fallback: String?
    /// The category's name. Emoji that match it are offered first.
    let name: String
    @State private var picks = false

    private static let common = ["🍔", "🛒", "🏠", "💡", "🚕", "⛽️", "✈️", "🛍️", "💊", "🎬", "📚", "🐶", "💇", "📱", "🎁", "💰"]

    private var offered: [String] {
        let matching = EmojiCatalog.search(name).prefix(6)
        return matching + Self.common.filter { !matching.contains($0) }
    }

    var body: some View {
        HStack(spacing: 14) {
            Button { picks = true } label: {
                Group {
                    if !emoji.isEmpty {
                        Text(emoji).font(.system(size: 34))
                    } else if let fallback {
                        Text(fallback).font(.system(size: 34)).opacity(0.35)
                    } else {
                        Image(systemName: "face.smiling").font(.system(size: 28)).foregroundStyle(Color.textSecondary)
                    }
                }
                .frame(width: 72, height: 72)
                .background(Color.track, in: Circle())
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "pencil").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.onAccent)
                        .frame(width: 24, height: 24).background(Color.accent, in: Circle())
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Emoji")
            .accessibilityValue(emoji.isEmpty ? "None" : emoji)
            .accessibilityHint("Shows all emoji")

            ScrollView(.horizontal) {
                HStack(spacing: 6) { ForEach(offered, id: \.self) { EmojiChoice(emoji: $0, chosen: $emoji) } }
                    .padding(.trailing, Metrics.margin)
            }
            .scrollIndicators(.hidden)
            .padding(.trailing, -Metrics.margin)
        }
        .sheet(isPresented: $picks) {
            EmojiSheet(emoji: $emoji)
                .presentationCornerRadius(Metrics.sheetRadius)
                .presentationBackground(Color.appBackground)
        }
    }
}

/// Every emoji in groups, with search. One that isn't listed can be typed into the search field.
private struct EmojiSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var emoji: String
    @State private var text = ""

    private var isSearching: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }
    private var picked: Binding<String> { Binding { emoji } set: { emoji = $0; dismiss() } }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Choose emoji")
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.textSecondary).accessibilityHidden(true)
                TextField("", text: $text, prompt: Text("Search, such as petrol").foregroundStyle(Color.textSecondary))
                    .textStyle(.body).foregroundStyle(Color.textPrimary).autocorrectionDisabled().submitLabel(.done)
                    .accessibilityLabel("Search emoji")
            }
            .padding(.horizontal, 16)
            .frame(minHeight: Metrics.buttonHeight)
            .background(Color.track, in: Capsule())
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if isSearching {
                        let found = EmojiCatalog.search(text)
                        if found.isEmpty {
                            Text("Nothing found. Try another word, or type any emoji from your keyboard here.")
                                .textStyle(.body).foregroundStyle(Color.textSecondary)
                        } else {
                            grid(found)
                        }
                    } else {
                        if !emoji.isEmpty {
                            Button("Remove \(emoji)") { picked.wrappedValue = "" }
                                .textStyle(.row).foregroundStyle(Color.danger).frame(minHeight: 44)
                        }
                        ForEach(EmojiCatalog.groups) { group in TitledSection(title: group.title) { grid(group.emoji) } }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 8)
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func grid(_ emoji: [String]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 6)], spacing: 6) {
            ForEach(emoji, id: \.self) { EmojiChoice(emoji: $0, chosen: picked) }
        }
    }
}

private struct EmojiChoice: View {
    let emoji: String
    @Binding var chosen: String

    var body: some View {
        let isChosen = emoji == chosen
        Button { chosen = emoji } label: {
            Text(emoji).font(.system(size: 26)).frame(width: 44, height: 44)
                .background(isChosen ? Color.accent.opacity(0.18) : .clear, in: Circle())
                .overlay(Circle().strokeBorder(isChosen ? Color.accentText : .clear, lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
