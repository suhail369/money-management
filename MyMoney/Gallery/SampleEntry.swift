import MoneyCore
import SwiftUI

struct SampleEntry: View {
    let store: SampleStore
    let onSaved: () -> Void

    @State private var kind = EntryKind.expense
    @State private var calculator = Calculator()
    @State private var category: MoneyCategory?
    @State private var note = ""
    @State private var picksCategory = false
    @FocusState private var editsNote: Bool

    private var amount: Money { calculator.value ?? .zero }

    var body: some View {
        let suggestions = editsNote ? store.notes.suggestions(for: note) : []
        VStack(spacing: 14) {
            // Hidden while typing, to leave room for more suggestions.
            if !editsNote {
                SegmentedPill(options: [.expense, .income, .transfer], selection: $kind) { $0.rawValue.capitalized }
                Spacer(minLength: 0)
            }
            amountView
            if !editsNote { Spacer(minLength: 0) }
            chips
            noteField
            if editsNote {
                ScrollView {
                    if !suggestions.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("From your notes").textStyle(.label).foregroundStyle(Color.textSecondary)
                            NoteSuggestionList(suggestions: suggestions) { note = $0; editsNote = false }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            } else {
                Keypad(calculator: $calculator)
                if amount > .zero {
                    Button("Save", action: save).buttonStyle(.pill())
                } else {
                    Button("Enter an amount") {}.buttonStyle(.pill(.blocked)).disabled(true)
                }
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .animation(.snappy(duration: 0.25), value: editsNote)
        .floatingSheet(isPresented: $picksCategory) { categoryGrid }
    }

    private var amountView: some View {
        VStack(spacing: 4) {
            Text("₹\(calculator.display)")
                .textStyle(.bigNumber)
                .foregroundStyle(calculator.isEmpty ? Color.textLargeMuted : .textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            Group {
                if calculator.value == nil {
                    Text("Can't divide by zero").foregroundStyle(Color.danger)
                } else if calculator.hasOperator {
                    Text("= \(amount.formatted())").foregroundStyle(Color.accentText)
                } else if let balance = store.ledger.balance(of: store.mainBank.id, on: store.today), kind == .expense {
                    Text("Main Bank will have \((balance - amount).formatted()) left").foregroundStyle(Color.textSecondary)
                } else {
                    Text(" ")
                }
            }
            .textStyle(.label)
        }
        .frame(maxWidth: .infinity)
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ChipButton(icon: category == nil ? "square.grid.2x2" : nil, title: category?.emojiAndName ?? "Category", isChosen: category != nil) {
                    editsNote = false
                    picksCategory = true
                }
                ChipButton(icon: "building.columns.fill", title: "Main Bank") {}
                ChipButton(icon: "calendar", title: "Today") {}
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private var noteField: some View {
        HStack {
            TextField("Note", text: $note, prompt: Text("Note").foregroundStyle(Color.textSecondary))
                .textStyle(.body)
                .foregroundStyle(Color.textPrimary)
                .focused($editsNote)
                .submitLabel(.done)
                .autocorrectionDisabled()
            if !note.isEmpty {
                Button { note = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textLargeMuted).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Clear note")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, note.isEmpty ? 16 : 4)
        .frame(minHeight: Metrics.buttonHeight)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(editsNote ? Color.accentText : .cardBorder))
    }

    private var categoryGrid: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Category").textStyle(.title).foregroundStyle(Color.textPrimary)
                Text("Samples only. Make your own in Settings, Categories.").textStyle(.label).foregroundStyle(Color.textSecondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84))], spacing: 16) {
                ForEach(store.categories) { item in
                    Button { category = item; picksCategory = false } label: {
                        VStack(spacing: 6) {
                            EmojiTile(text: item.emoji)
                            Text(item.name).textStyle(.label).foregroundStyle(Color.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func save() {
        store.addExpense(amount, category: category ?? store.food, note: note)
        onSaved()
    }
}
