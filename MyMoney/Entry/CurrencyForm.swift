import MoneyCore
import MoneyStorage
import SwiftUI

/// What was paid in another currency. Two of the amount, the rate and the rupees make the third.
struct CurrencyForm: View {
    private enum Problem: LocalizedError {
        case noAmount, noRate, outOfRange

        var errorDescription: String? {
            switch self {
            case .noAmount: "Enter the amount"
            case .noRate: "Enter the rate or the rupees"
            case .outOfRange: "This is too much or too little in rupees. Check the rate."
            }
        }
    }

    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let isMoneyIn: Bool
    /// The entry being changed. Its own rate isn't the last one.
    let entryID: UUID
    /// No currency was chosen yet.
    let isNew: Bool
    /// The amount in the other currency, or nil to remove it, and the rupees.
    let onDone: (ForeignAmount?, Money?) -> Void
    @State private var form: CurrencyExchange
    @State private var picksCurrency = false

    init(_ draft: EntryDraft, in ledger: Ledger, onDone: @escaping (ForeignAmount?, Money?) -> Void) {
        (isMoneyIn, entryID, self.isNew, self.onDone) = (draft.kind != .expense, draft.id, draft.original == nil, onDone)
        let code = draft.original?.code ?? ledger.usedCurrencies.first ?? "USD"
        _form = State(initialValue: CurrencyExchange(code: code, original: draft.original, rupees: draft.amount, lastRate: ledger.lastRate(for: code, besides: draft.id)))
    }

    var body: some View {
        let sign = Currencies.sign(of: form.code)
        FormSheet(title: "\(isMoneyIn ? "Received" : "Paid") in another currency", buttonTitle: "Done", edited: [form], save: save) {
            Button { picksCurrency = true } label: {
                FormField(label: "Currency") {
                    HStack {
                        Text(Currencies.named(form.code).name).multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textSecondary).accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(.plain)
            DecimalField(label: "Amount", sign: sign, decimals: 3, startsEditing: isNew, value: Binding { form.amount } set: { form.setAmount($0) })
            DecimalField(label: "Rate", sign: "₹", decimals: 6, after: "for \(sign)\(sign.last?.isLetter == true ? " " : "")1",
                         value: Binding { form.rate.map { ExchangeRate($0).shown } } set: { form.setRate($0) })
            MoneyField(label: "In rupees", hint: "Did your bank charge something else? Correct it here, and the rate follows.",
                       amount: Binding { form.rupees } set: { form.setRupees($0) })
            if !isNew {
                Button("Remove currency") { onDone(nil, nil); dismiss() }.buttonStyle(.pill(.blocked)).accessibilityHint("The amount in rupees stays")
            }
        }
        .sheet(isPresented: $picksCurrency) {
            CurrencyPicker(selected: form.code) { form.choose($0, lastRate: store.ledger.lastRate(for: $0, besides: entryID)) }.appSheet()
        }
    }

    private func save() throws {
        guard let result = form.result else { throw form.amount == nil ? Problem.noAmount : form.rate == nil ? .noRate : .outOfRange }
        onDone(result.original, result.rupees)
    }
}

private struct CurrencyPicker: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let selected: String
    let onPick: (String) -> Void
    @State private var text = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        let found = Currencies.search(text), used = store.ledger.usedCurrencies
        let first = used.compactMap { code in found.first { $0.code == code } }, others = found.filter { !used.contains($0.code) }
        VStack(spacing: 0) {
            SheetHeader(title: "Currency")
            SearchField(label: "Search currencies", prompt: "Name or code", text: $text, isTyping: $isTyping)
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 6)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !first.isEmpty { section("Used before", first) }
                    if !others.isEmpty { section(first.isEmpty ? nil : "All others", others) }
                    if found.isEmpty { Text("No currency has this name or code").textStyle(.body).foregroundStyle(Color.textSecondary).padding(.top, 20) }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    @ViewBuilder private func section(_ title: String?, _ currencies: [Currency]) -> some View {
        if let title {
            Text(title).textStyle(.label).foregroundStyle(Color.textSecondary).padding(.top, 14).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
        }
        ForEach(currencies) { currency in
            Button { onPick(currency.code); dismiss() } label: {
                HStack(spacing: 12) {
                    Text(currency.name).textStyle(.row).foregroundStyle(Color.textPrimary).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Text(currency.code).textStyle(.label).foregroundStyle(Color.textSecondary)
                    if currency.code == selected {
                        Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.accentText).accessibilityHidden(true)
                    }
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(currency.code == selected ? .isSelected : [])
        }
    }
}
