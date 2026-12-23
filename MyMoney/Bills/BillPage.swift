import MoneyCore
import MoneyStorage
import SwiftUI

/// A card's latest bill, what is on it, and how the next one is filling up.
struct BillPage: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let cardID: UUID

    var body: some View {
        let card = store.ledger.account(cardID)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                if let bills = store.ledger.bills(of: cardID, on: store.today) {
                    VStack(alignment: .leading, spacing: Metrics.cardGap) {
                        summary(bills.latest)
                        if let before = bills.before { question(before, latest: bills.latest) }
                    }
                    entries(bills.latest)
                    next(bills.next)
                    more(bills.card)
                } else if let card {
                    EmptyState(symbol: "calendar", title: "Add its statement and due day", message: "Copy them from the card's latest statement. The app then works out each bill.",
                               buttonTitle: "Add the days") { router.sheet = .billDays(cardID: card.id) }
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle(card?.name ?? "Card")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: The bill

    private func summary(_ bill: Bill) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack { heading(bill); Spacer(minLength: 8); status(bill) }
                VStack(alignment: .leading, spacing: 2) { heading(bill); status(bill) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { amount(bill); Spacer(minLength: 8); change(bill) }
                VStack(alignment: .leading, spacing: 0) { amount(bill); change(bill) }
            }
            if let detail = detail(bill) { Text(detail).textStyle(.label).foregroundStyle(Color.textSecondary) }
            switch bill.status {
            case .due:
                ButtonPair {
                    Button("Pay bill") { router.sheet = .payBill(cardID: cardID, isForBill: true) }.buttonStyle(.pill())
                    Button("Already paid") { mark(bill, isPaid: true) }.buttonStyle(.pill(.secondary)).accessibilityHint("Changes no balance")
                }
            case .paid where bill.paidOn == nil:
                Button("Not paid yet") { mark(bill, isPaid: false) }.buttonStyle(.pill(.secondary))
            case .paid, .nothing: EmptyView()
            }
        }
        .card()
    }

    private func heading(_ bill: Bill) -> some View { Text(bill.title).textStyle(.body).foregroundStyle(Color.textSecondary) }

    @ViewBuilder private func status(_ bill: Bill) -> some View {
        switch bill.status {
        case .due: Text(bill.dueText(today: store.today)).textStyle(.label).fontWeight(.medium).foregroundStyle(bill.dueColor(today: store.today))
        case .paid: Text(bill.paidText).textStyle(.label).fontWeight(.medium).foregroundStyle(Color.income)
        case .nothing: Text("Nothing to pay").textStyle(.label).fontWeight(.medium).foregroundStyle(Color.textSecondary)
        }
    }

    private func amount(_ bill: Bill) -> some View {
        AmountText(amount: bill.status == .due ? bill.left : bill.amount, style: .number, showsPaise: bill.amount.paise % 100 != 0 || bill.left.paise % 100 != 0)
    }

    private func change(_ bill: Bill) -> some View {
        Button { router.sheet = .changeBill(bill) } label: {
            Text("Change").textStyle(.body).fontWeight(.medium).foregroundStyle(Color.accentText).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Change the amount or due day")
    }

    private func detail(_ bill: Bill) -> String? {
        let part: String? = switch bill.status {
        case .due where bill.payments > .zero: "\(bill.payments.formatted()) of \(bill.amount.formatted()) is paid."
        case .paid where bill.payments > .zero && bill.payments != bill.amount: "You paid \(bill.payments.formatted())."
        case .nothing where bill.amount.isNegative: "Your bank owes you this. It comes off your next bill, so enter the bank's amount then."
        default: nil
        }
        let typed = bill.isTyped && bill.amount != bill.counted ? "Changed by you. The entries below add up to \(bill.counted.formatted())." : nil
        let texts = [part, typed].compactMap(\.self)
        return texts.isEmpty ? nil : texts.joined(separator: "\n")
    }

    private func mark(_ bill: Bill, isPaid: Bool) {
        var answer = bill.currentAnswer
        answer.isPaid = isPaid
        save(answer, for: bill, saying: isPaid ? "Marked as paid" : "Still to pay")
    }

    private func save(_ answer: BillAnswer, for bill: Bill, saying text: String) {
        let undo = store.undo(of: bill)
        router.attempt {
            try store.save(answer)
            router.say(text) { router.attempt { try store.send(undo) } }
        }
    }

    // MARK: The bill before

    private func question(_ before: Bill, latest: Bill) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(before.left.formatted()) of the bill before wasn't marked as paid").textStyle(.row).foregroundStyle(Color.textPrimary)
            Text("If it wasn't paid by \(latest.statementDay.shortDate), your bank added it to this bill.").textStyle(.label).foregroundStyle(Color.warning)
            ButtonPair {
                Button("It was paid") {
                    var answer = before.currentAnswer
                    answer.isPaid = true
                    save(answer, for: before, saying: "Marked as paid")
                }
                .buttonStyle(.pill(.secondary))
                Button("Add it") {
                    var answer = latest.currentAnswer
                    answer.amount = max(.zero, latest.amount) + before.left
                    save(answer, for: latest, saying: "Added to this bill")
                }
                .buttonStyle(.pill(.secondary))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.warningBackground, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    // MARK: What is on it

    @ViewBuilder private func entries(_ bill: Bill) -> some View {
        let entries = store.ledger.entries(in: bill)
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { entriesTitle; Spacer(minLength: 8); range(bill) }
                VStack(alignment: .leading, spacing: 2) { entriesTitle; range(bill) }
            }
            if entries.isEmpty {
                Text("Nothing was added on this card in these days.").textStyle(.body).foregroundStyle(Color.textSecondary).padding(.top, 6)
            }
            ForEach(entries) { EntryLine(entry: $0, isOnBill: true) }
        }
    }

    private var entriesTitle: some View {
        Text("In this bill").textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
    }

    private func range(_ bill: Bill) -> some View {
        Text("\(bill.firstDay.shortDate) – \(bill.statementDay.shortDate)").textStyle(.label).foregroundStyle(Color.textSecondary)
    }

    private func next(_ bill: Bill) -> some View {
        VStack(spacing: 8) {
            DetailLine(title: "Next bill so far", value: max(.zero, bill.amount).formatted())
            DetailLine(title: "Statement on", value: bill.statementDay.nearTitle)
            DetailLine(title: "Due on", value: bill.dueDay.nearTitle)
        }
        .card()
    }

    private func more(_ card: Account) -> some View {
        let id = card.limitGroupID.map(CreditLine.ID.limitGroup) ?? .account(card.id)
        return VStack(spacing: 0) {
            if let days = card.billDays {
                ChoiceRow(title: "Statement and due day", detail: days.title, symbol: "calendar", color: .iconViolet) { router.sheet = .billDays(cardID: card.id) }
            }
            // Coming from the limit's own page, back is enough.
            if !router.path.contains(.creditLine(id)) {
                ChoiceRow(title: store.title(of: id), detail: store.ledger.creditLine(id, on: store.today).map { "\($0.left.formatted()) left of \($0.limit.formatted())" } ?? "Limit not set yet",
                          symbol: "creditcard.fill", color: .iconBlack) { router.path.append(.creditLine(id)) }
            }
        }
    }
}
