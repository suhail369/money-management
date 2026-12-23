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
    /// Less was paid than the app had worked out, and it was still all of the bill.
    @State private var isWhole = false
    @State private var problem: String?

    private let isForBill: Bool
    /// The amount that was filled in, to tell it from a typed one.
    @State private var filledIn: Money?

    init(cardID: UUID?, isForBill: Bool = false) {
        self.isForBill = isForBill
        _cardID = State(initialValue: cardID)
    }

    private var banks: [Account] { store.ledger.accounts.filter { $0.group.isSpendable && !$0.isHidden } }
    private var cards: [Account] { store.ledger.accounts.filter { $0.group == .creditCard && !$0.isHidden } }
    private var bank: Account? { banks.first { $0.id == fromID } ?? banks.first { $0.owner == .mine } ?? banks.first }
    /// The one that is due first, when none was chosen.
    private var card: Account? {
        cards.first { $0.id == cardID } ?? store.ledger.bills(on: store.today).toPay.first?.card ?? cards.first
    }
    /// What this payment goes to, unless it was made before the statement.
    private var bill: Bill? {
        guard let card, let bill = store.ledger.bills(of: card.id, on: store.today)?.latest, bill.status == .due, day >= bill.statementDay else { return nil }
        return bill
    }
    /// The iPhone can't know the bank's fees or rounding, so it asks.
    private var asksIfWhole: Bool { calculator.value.map { amount in amount > .zero && bill.map { amount < $0.left } ?? false } ?? false }
    /// A payment made for a bill can't be from before its statement.
    private var dates: ClosedRange<Date> {
        let last = store.today.date().addingTimeInterval(11 * 3600)
        let first = isForBill ? card.flatMap { store.ledger.bills(of: $0.id, on: store.today)?.latest.statementDay.date() } : nil
        return min(first ?? .distantPast, last)...last
    }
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
                        KeypadAmount(calculator: calculator)
                        Text(outcome).textStyle(.label).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                        if calculator.isEmpty {
                            VStack(spacing: 6) {
                                if let bill { ChoiceChip(title: "\(bill.title), \(bill.left.formatted())", isSelected: false) { calculator = Calculator(bill.left) } }
                                if let dues { ChoiceChip(title: "All dues, \(dues.formatted())", isSelected: false) { calculator = Calculator(dues) } }
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(.top, 8)
                    VStack(spacing: 0) {
                        row("From") { picker(banks, chosen: bank, label: "From") { fromID = $0 } }
                        DashedLine()
                        row("To") { picker(cards, chosen: card, label: "To") { cardID = $0 } }
                        DashedLine()
                        row("Paid on") {
                            DatePicker("Paid on", selection: $date, in: dates, displayedComponents: .date).labelsHidden()
                        }
                    }
                    .card(padding: 14)
                    if asksIfWhole, let bill, let amount = calculator.value {
                        Toggle(isOn: $isWhole) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("That was the whole bill").textStyle(.row).foregroundStyle(Color.textPrimary)
                                Text(isWhole ? "Marks the \(bill.title.lowercasedFirst) as paid" : "\((bill.left - amount).formatted()) stays due").textStyle(.label).foregroundStyle(Color.textSecondary)
                            }
                        }
                        .tint(.accent)
                        .card(padding: 14)
                    }
                    AlreadyInCard(kind: .transfer, day: day, fromID: bank?.id, toID: card?.id, isInFrom: $isInBank, isInTo: $isInCard)
                }
                .padding(.horizontal, Metrics.margin)
            }
            .scrollIndicators(.hidden)
            Keypad(calculator: $calculator).padding(.horizontal, Metrics.margin).padding(.top, 10)
            SaveButton(title: payment == nil ? "Enter an amount" : "Save payment", isEnabled: payment != nil, problem: $problem, action: save)
        }
        .onChange(of: day) { (isInBank, isInCard) = (false, false) }
        .onChange(of: bank?.id) { isInBank = false }
        .onChange(of: card?.id) {
            (isInCard, isWhole) = (false, false)
            // Another card has another bill.
            if filledIn != nil, calculator.value == filledIn { fillIn() }
        }
        .onAppear { if isForBill, calculator.isEmpty { fillIn() } }
    }

    private var outcome: String {
        guard let payment else { return "This records the payment. It doesn't move money." }
        return [LedgerEntry.Side.from, .to].compactMap { store.outcomeText(of: payment, $0) }.joined(separator: "\n")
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

    private func fillIn() {
        filledIn = bill?.left
        calculator = filledIn.map { Calculator($0) } ?? Calculator()
    }

    private func save() throws {
        guard let payment else { return }
        let closed = asksIfWhole && isWhole ? bill : nil, undo = closed.map(store.undo)
        try store.save(payment, closing: closed)
        router.say("Payment saved") {
            router.attempt {
                try store.delete(entryID: payment.id)
                try undo?()
            }
        }
        dismiss()
    }
}
