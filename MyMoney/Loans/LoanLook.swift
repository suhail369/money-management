import MoneyCore
import MoneyStorage
import SwiftUI

extension Day {
    /// Such as `Aug 2040`.
    var monthTitle: String { date().formatted(.dateTime.month(.abbreviated).year()) }
}

/// Such as `2 years 9 months`.
func spanText(months: Int) -> String {
    [months >= 12 ? counted(months / 12, "year", "years") : nil, months % 12 > 0 || months < 12 ? counted(months % 12, "month", "months") : nil].compactMap(\.self).joined(separator: " ")
}

extension LoanFuture {
    /// Such as `Aug 2040`.
    var closesText: String {
        switch self {
        case .closes(let outlook): outlook.closes.monthTitle
        case .never: "Never"
        case .paidOff: "Paid off"
        }
    }

    var interestText: String { outlook?.interest.inWholeRupees.formatted() ?? "–" }
    var emisText: String { outlook.map { "\($0.emisLeft)" } ?? "–" }
}

extension MoneyStore {
    var loanAccounts: [Account] { ledger.accounts.filter { $0.group == .loan && !$0.isHidden } }

    /// The form for a new loan, for a loan account without details, or for a loan that is there.
    func loanForm(_ id: UUID? = nil) -> LoanDraft {
        var draft = id.map { ledger.loanDraft($0, categories: categories, today: today) } ?? LoanDraft()
        guard draft.isNew else { return draft }
        let usual = ledger.account(ledger.draft(.expense, on: today).accountID)
        draft.payFrom = (usual?.group.isSpendable == true ? usual : ledger.accounts.first { $0.group.isSpendable && !$0.isHidden })?.id
        draft.categoryID = categories.forLoans
        return draft
    }

    func loanFuture(_ id: UUID, _ change: LoanChange = LoanChange()) -> LoanFuture? { ledger.future(of: id, on: today, change) }

    /// Such as `Main Bank is ₹4,000 short for the EMI on Sun 10 Jan`.
    func text(of shortfall: LoanShortfall) -> String {
        "\(ledger.account(shortfall.accountID)?.name ?? "Your account") will be \(shortfall.missing.formatted()) short for the EMI on \(text(ofComing: shortfall.day))"
    }
}

/// A loan on Home and in the list of loans: what is still to pay, and when it closes.
struct LoanCard: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    let account: Account

    var body: some View {
        if let loan = store.ledger.loan(account.id), let owed = store.ledger.owed(on: account.id, store.today) {
            let isPaidOff = owed <= .zero, percent = Int(loan.paidOff(owed: owed) * 100)
            VStack(alignment: .leading, spacing: 12) {
                let name = Text(account.name).textStyle(.row).foregroundStyle(Color.textPrimary)
                let badge = Badge(text: isPaidOff ? "Paid off" : "\(percent)% paid off", tone: isPaidOff ? .good : .neutral).fixedSize()
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) { name; badge }
                } else {
                    HStack { name.lineLimit(1); Spacer(minLength: 8); badge }
                }
                if !isPaidOff {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) { amount(owed) }
                        VStack(alignment: .leading, spacing: 2) { amount(owed) }
                    }
                    TickBar(fraction: loan.paidOff(owed: owed), color: .accentText)
                    ViewThatFits(in: .horizontal) {
                        HStack { closes; Spacer(minLength: 8); next(loan) }
                        VStack(alignment: .leading, spacing: 2) { closes; next(loan) }
                    }
                    .textStyle(.label)
                    .foregroundStyle(Color.textSecondary)
                    if let shortfall = store.ledger.shortfall(of: account.id, on: store.today) {
                        Text(store.text(of: shortfall)).textStyle(.label).fontWeight(.medium).foregroundStyle(Color.danger).multilineTextAlignment(.leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private func amount(_ owed: Money) -> some View {
        AmountText(amount: owed, style: .number, showsPaise: owed.paise % 100 != 0)
        Text("still to pay").textStyle(.label).foregroundStyle(Color.textSecondary)
    }

    @ViewBuilder private var closes: some View {
        switch store.loanFuture(account.id) {
        case .closes(let outlook): Text("Closes in \(outlook.closes.monthTitle)")
        case .never: Text("Never closes at this EMI").fontWeight(.medium).foregroundStyle(Color.danger)
        case .paidOff, nil: EmptyView()
        }
    }

    private func next(_ loan: Loan) -> some View { Text("EMI on \(store.ledger.nextEMI(of: loan, after: store.today).shortDate)") }
}

/// Offers to add the rate and EMI to a loan that is only a figure.
struct LoanOffer: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconTile(symbol: "percent", color: .iconViolet)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add its rate and EMI").textStyle(.row).foregroundStyle(Color.textPrimary)
                    Text("See the interest, and when it closes").textStyle(.label).foregroundStyle(Color.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .card(dashed: true, padding: 14)
        }
        .buttonStyle(.plain)
    }
}

/// How a loan goes on now, next to how it would go on.
struct LoanComparison: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let now: LoanFuture?
    let then: LoanFuture?
    /// Such as `With this`.
    let title: String
    /// Only when it changes.
    var emis: (now: Money, then: Money)?

    private var lines: [(title: String, now: String, then: String)] {
        [("Closes in", now?.closesText ?? "–", then?.closesText ?? "–"), ("EMIs left", now?.emisText ?? "–", then?.emisText ?? "–"),
         emis.flatMap { $0.now == $0.then ? nil : ("EMI", $0.now.formatted(), $0.then.formatted()) }, ("Interest", now?.interestText ?? "–", then?.interestText ?? "–")].compactMap(\.self)
    }

    var body: some View {
        Group {
            // Two columns of figures don't fit when the text is very large.
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 16) {
                    part("Now") { $0.now }
                    DashedLine()
                    part(title) { $0.then }
                }
            } else {
                Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 9) {
                    GridRow {
                        Color.clear.frame(width: 1, height: 1).gridColumnAlignment(.leading)
                        Text("Now").foregroundStyle(Color.textSecondary)
                        Text(title).foregroundStyle(Color.accentText)
                    }
                    .textStyle(.label)
                    .fontWeight(.medium)
                    .accessibilityHidden(true)
                    ForEach(lines, id: \.title) { line in
                        GridRow {
                            Text(line.title).foregroundStyle(Color.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
                            Text(line.now).foregroundStyle(Color.textPrimary)
                            Text(line.then).fontWeight(.semibold).foregroundStyle(Color.textPrimary)
                        }
                        .textStyle(.body)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(lines.map { "\($0.title): now \($0.now), \(title.lowercased()) \($0.then)." }.joined(separator: " "))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func part(_ title: String, value: @escaping ((title: String, now: String, then: String)) -> String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
            ForEach(lines, id: \.title) { DetailLine(title: $0.title, value: value($0)) }
        }
    }
}

/// What a change does to the interest and the closing date, in large text.
struct LoanGain: View {
    let now: LoanFuture?
    let then: LoanFuture?
    /// Paid once to make the change.
    var fee = Money.zero

    var body: some View {
        if case .never = then {
            RedNote(title: "It would never close", detail: "The payments don't cover the interest.")
        } else if let then = then?.outlook {
            VStack(alignment: .leading, spacing: 2) {
                if let now = now?.outlook {
                    let saved = (now.interest - then.interest - fee).inWholeRupees, months = then.closes.inMonth.months(until: now.closes.inMonth)
                    Text(saved.isNegative ? "It costs you" : "You save").textStyle(.body).foregroundStyle(Color.textSecondary)
                    Text((saved.isNegative ? -saved : saved).formatted()).textStyle(.amount).foregroundStyle(saved > .zero ? Color.income : .textPrimary)
                        .lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
                    Text("\(detail(saved)). Closes in \(then.closes.monthTitle)\(months == 0 ? "" : ", \(spanText(months: abs(months))) \(months > 0 ? "sooner" : "later")").")
                        .textStyle(.body).foregroundStyle(Color.textPrimary)
                } else {
                    Text("It closes in").textStyle(.body).foregroundStyle(Color.textSecondary)
                    Text(then.closes.monthTitle).textStyle(.amount).foregroundStyle(Color.income)
                    Text("Without this, it never does.").textStyle(.body).foregroundStyle(Color.textPrimary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func detail(_ saved: Money) -> String {
        fee > .zero ? "After the fee of \(fee.formatted())" : saved.isNegative ? "More interest" : "Less interest"
    }
}

// MARK: - Fields

/// A yearly interest rate.
struct RateField: View {
    let label: String
    var hint: String?
    /// In hundredths of a percent.
    @Binding var rate: Int?

    var body: some View {
        DecimalField(label: label, hint: hint, sign: "", after: "% a year", value: Binding { rate.map { Decimal($0) / 100 } } set: { typed in
            rate = typed.map { NSDecimalNumber(decimal: min($0, 1_000) * 100).intValue }
        })
    }
}

struct MonthsField: View {
    let label: String
    var hint: String?
    @Binding var months: Int?

    var body: some View {
        DecimalField(label: label, hint: hint, sign: "", decimals: 0, after: "months", value: Binding { months.map { Decimal($0) } } set: { typed in
            months = typed.map { NSDecimalNumber(decimal: min($0, 1_200)).intValue }
        })
    }
}

/// Around the end of a month: whether the bank has added the interest to its figure.
struct InterestQuestion: View {
    @Environment(MoneyStore.self) private var store
    @Binding var hasInterest: Bool

    var body: some View {
        let isLastDay = store.today == store.today.inMonth.lastDay, month = isLastDay ? store.today.inMonth : store.today.inMonth.previous
        CheckRow(title: "The interest of \(month.name) is in it", detail: hasInterest ? "Look for interest in your loan statement. Untick it if it isn't there yet." : "The app adds it tomorrow", isOn: hasInterest) {
            hasInterest.toggle()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .card(padding: 0)
    }
}
