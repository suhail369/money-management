import MoneyCore
import MoneyStorage
import SwiftUI

/// Records a card bill payment as money moving from a bank to a card, never as spending.
struct PayBillView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var calculator = Calculator()
    @State private var fromID: UUID?
    @State private var cardID: UUID?
    @State private var date = Date()
    @State private var isInBank = false
    @State private var isInCard = false
    @State private var problem: String?

    init(cardID: UUID?) { _cardID = State(initialValue: cardID) }

    private var banks: [Account] { store.ledger.accounts.filter { $0.group.isSpendable && !$0.isHidden } }
    private var cards: [Account] { store.ledger.accounts.filter { $0.group == .creditCard && !$0.isHidden } }
    private var bank: Account? { banks.first { $0.id == fromID } ?? banks.first { $0.owner == .mine } ?? banks.first }
    private var card: Account? { cards.first { $0.id == cardID } ?? cards.first }
    private var day: Day { Day(date) }
    private var line: CreditLine.ID? { card.map { $0.limitGroupID.map(CreditLine.ID.limitGroup) ?? .account($0.id) } }

    private var dues: Money? {
        guard let card, let line else { return nil }
        let owed = store.ledger.amountOwed(onGroupedCard: card.id, on: store.today) ?? store.ledger.creditLine(line, on: store.today)?.dues
        return owed.flatMap { $0 > .zero ? $0 : nil }
    }

    private var payment: LedgerEntry? {
        guard let bank, let card, let amount = calculator.value else { return nil }
        return try? store.billPayment(from: bank.id, to: card.id, amount: amount, day: day, isInFromFigure: isInBank, isInCardFigure: isInCard)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Card bill payment")
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 6) {
                        Text("₹\(calculator.display)")
                            .textStyle(.bigNumber)
                            .foregroundStyle(calculator.isEmpty ? Color.textLargeMuted : .textPrimary)
                            .lineLimit(1).minimumScaleFactor(0.4)
                        Text(outcome).textStyle(.label).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                        if let dues, calculator.isEmpty {
                            ChoiceChip(title: "All dues, \(dues.formatted())", isSelected: false) { calculator = Calculator(dues) }.padding(.top, 4)
                        }
                    }
                    .padding(.top, 8)
                    VStack(spacing: 0) {
                        row("From") { picker(banks, chosen: bank, label: "From") { fromID = $0 } }
                        DashedLine()
                        row("To") { picker(cards, chosen: card, label: "To") { cardID = $0 } }
                        DashedLine()
                        row("Paid on") {
                            DatePicker("Paid on", selection: $date, in: ...store.today.date().addingTimeInterval(11 * 3600), displayedComponents: .date).labelsHidden()
                        }
                    }
                    .card(padding: 14)
                    included
                }
                .padding(.horizontal, Metrics.margin)
            }
            .scrollIndicators(.hidden)
            Keypad(calculator: $calculator).padding(.horizontal, Metrics.margin)
            SaveButton(title: payment == nil ? "Enter an amount" : "Save payment", isEnabled: payment != nil, problem: $problem, action: save)
        }
        .onChange(of: day) { (isInBank, isInCard) = (false, false) }
        .onChange(of: bank?.id) { isInBank = false }
        .onChange(of: card?.id) { isInCard = false }
    }

    /// Asked only when the payment is dated the same day a figure was confirmed.
    @ViewBuilder private var included: some View {
        let asksBank = bank.map { store.asksIfIncluded(accountID: $0.id, day: day) } ?? false
        let asksCard = card.map { store.asksIfIncluded(accountID: $0.id, day: day) } ?? false
        if asksBank || asksCard {
            VStack(alignment: .leading, spacing: 4) {
                Text("Paid before you confirmed?").textStyle(.row).foregroundStyle(Color.textPrimary)
                Text("Tick a figure if it already had this payment in it.").textStyle(.label).foregroundStyle(Color.textSecondary)
                if asksBank, let bank { CheckRow(title: "\(bank.name) balance", isOn: isInBank) { isInBank.toggle() } }
                if asksCard, let line { CheckRow(title: "\(store.title(of: line)) limit", isOn: isInCard) { isInCard.toggle() } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    private var outcome: String {
        guard let payment, let bank, let line else { return "This records the payment. It doesn't move money." }
        let after = store.ledger.adding(payment)
        let left = after.balance(of: bank.id, on: store.today).map { "\(bank.name) will have \($0.formatted())" }
        let free = after.creditLine(line, on: store.today).map { "\(store.title(of: line)) will have \($0.left.formatted()) left" }
        return [left, free].compactMap(\.self).joined(separator: "\n")
    }

    private func row(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack {
            Text(title).textStyle(.body).foregroundStyle(Color.textSecondary)
            Spacer()
            content()
        }
        .frame(minHeight: 48)
    }

    private func picker(_ accounts: [Account], chosen: Account?, label: String, pick: @escaping (UUID) -> Void) -> some View {
        Menu {
            ForEach(accounts) { account in Button(account.name, systemImage: account.group.symbol) { pick(account.id) } }
        } label: {
            HStack(spacing: 6) {
                Text(chosen?.name ?? "Choose").foregroundStyle(Color.textPrimary).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").foregroundStyle(Color.textSecondary).imageScale(.small)
            }
            .textStyle(.row)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(label), \(chosen?.name ?? "not chosen")")
    }

    private func save() throws {
        guard let payment else { return }
        try store.restore(payment)
        router.say("Payment saved") { try? store.delete(entryID: payment.id) }
        dismiss()
    }
}
