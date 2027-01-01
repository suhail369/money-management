import MoneyCore
import MoneyStorage
import SwiftUI

/// Adds or edits a bank account, card or anything else that holds money.
struct AccountForm: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    private let isNew: Bool
    @State private var draft: Account
    @State private var limit: Money?
    /// Balance, or available limit. Nil when left empty.
    @State private var figure: Money?
    /// Where a new card gets its limit from. Nil for its own.
    @State private var sameAs: CreditLine.ID?
    @State private var isSharing = false
    /// Zero until chosen.
    @State private var statementDay: Int
    @State private var dueDay: Int
    @State private var isDeleting = false

    init(adding group: AccountGroup) { self.init(nil, group) }

    init(editing account: Account?) { self.init(account, .bank) }

    private init(_ account: Account?, _ group: AccountGroup) {
        isNew = account == nil
        let draft = account ?? Account(name: "", group: group)
        _draft = State(initialValue: draft)
        _limit = State(initialValue: draft.creditLimit > .zero ? draft.creditLimit : nil)
        _statementDay = State(initialValue: draft.billDays?.statement ?? 0)
        _dueDay = State(initialValue: draft.billDays?.due ?? 0)
    }

    private var isCard: Bool { draft.group == .creditCard }
    private var kinds: [AccountGroup] {
        if isNew { return [.bank, .creditCard] + AccountGroup.bankKinds.dropFirst() }
        // A loan with a rate and EMI stays one.
        return isCard ? [.creditCard] : store.ledger.loan(draft.id) != nil ? [.loan] : AccountGroup.bankKinds
    }

    var body: some View {
        FormSheet(title: "\(isNew ? "Add" : "Edit") \(isCard ? "card" : "account")", buttonTitle: "Save",
                  edited: [draft, limit, figure, sameAs, statementDay, dueDay], save: save) {
            FormField(label: "Name") {
                TextField("", text: $draft.name, prompt: Text(isCard ? "Such as Travel Card" : draft.group == .prepaid ? "Such as Google Pay" : "Such as Main Bank").foregroundStyle(Color.textSecondary))
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Name")
            }
            if kinds.count > 1 {
                ChipRow(shown: draft.group.title) {
                    ForEach(kinds, id: \.self) { kind in
                        ChoiceChip(symbol: kind.symbol, title: kind.title, isSelected: draft.group == kind) { draft.group = kind }.id(kind.title)
                    }
                }
            }
            if draft.group == .prepaid { wallet }
            if draft.group == .loan { loan }
            VStack(alignment: .leading, spacing: 6) {
                SegmentedPill(options: [Owner.mine, .family], selection: $draft.owner) { $0 == .mine ? "Mine" : "Family" }
                if draft.owner == .family {
                    Text("Family money stays out of your totals and budget.").textStyle(.label).foregroundStyle(Color.textSecondary)
                        .padding(.horizontal, 14)
                }
            }
            if isCard {
                cardLimit
                billDays
            } else if isNew {
                balanceField
            } else {
                FigureField(target: .account(draft.id))
            }
            if !isNew { removal }
        }
        .sheet(isPresented: $isDeleting) {
            if let account = store.ledger.account(draft.id) { DeleteAccountView(account: account).appSheet() }
        }
        .sheet(isPresented: $isSharing) { ShareLimitForm(from: store.ledger.lineNow(.account(draft.id)), in: store.ledger).appSheet() }
    }

    /// The usual names, and when it is right to use one.
    private var wallet: some View {
        VStack(alignment: .leading, spacing: 8) {
            let left = ["Google Pay", "PhonePe", "Paytm", "Amazon Pay"].filter { name in !store.ledger.accounts.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame } }
            if isNew, !left.isEmpty {
                ChipRow { ForEach(left, id: \.self) { name in ChoiceChip(title: name, isSelected: draft.name == name) { draft.name = name } } }
            }
            Text("For money you keep in the app itself. When a UPI payment goes straight from your bank, choose the bank for it, so that its balance stays right.")
                .textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14)
        }
    }

    /// A loan can do more with its rate and EMI. They have their own form.
    @ViewBuilder private var loan: some View {
        if store.ledger.loan(draft.id) != nil {
            ChoiceRow(title: "Rate, EMI and payments", detail: "On their own form", symbol: "percent", color: .iconViolet) { router.sheet = .loan(store.loanForm(draft.id)) }
        } else {
            LoanOffer {
                var form = store.loanForm(isNew ? nil : draft.id)
                form.name = draft.name
                if isNew { form.owed = figure }
                router.sheet = .loan(form)
            }
        }
    }

    private var balanceField: some View {
        MoneyField(label: draft.group.isDebt ? "Amount you owe now" : "Balance now",
                   hint: "Copy it from \(draft.group == .prepaid ? "the wallet" : "your bank") app. Leave empty to set it later.", amount: $figure)
    }

    // MARK: Card limit

    @ViewBuilder private var cardLimit: some View {
        if isNew {
            newCardLimit
        } else if let groupID {
            let others = store.cardNames(on: .limitGroup(groupID), without: draft.id), limit = store.ledger.groups.first { $0.id == groupID }?.limit ?? .zero
            FigureField(target: .limitGroup(groupID))
            if others.isEmpty { ShareLimitRow { isSharing = true } } else {
                ShareLimitRow(title: "Shared with \(others)", detail: "One limit of \(limit.formatted()). Tap to change.") { isSharing = true }
            }
        } else {
            LimitFields(limit: $limit, available: $figure, asksAvailable: asksAvailable, target: .account(draft.id))
            if store.hasSeveralCards { ShareLimitRow { isSharing = true } }
        }
    }

    /// As stored, because it changes while this form is open.
    private var groupID: UUID? { store.ledger.account(draft.id)?.limitGroupID }

    /// A new card can take the limit of one that is there, so nothing is typed twice.
    @ViewBuilder private var newCardLimit: some View {
        let lines = store.ledger.creditLineIDs
        if !lines.isEmpty {
            MenuRow(title: "Same limit as", options: [nil] + lines, selection: Binding { sameAs } set: { choose($0) }) { $0.map { store.cardNames(on: $0) } ?? "No other card" }
                .padding(.vertical, -6).card(padding: 14)
        }
        if case .limitGroup = sameAs, let sameAs {
            let line = store.ledger.creditLine(sameAs, on: store.today)
            FormField(label: "Limit left", hint: line.map { "One limit of \($0.limit.formatted()) for all of these cards." } ?? "One limit for all of these cards.") {
                Text(line?.left.formatted() ?? "Not set yet")
            }
        } else {
            LimitFields(limit: $limit, available: $figure, asksAvailable: true)
        }
    }

    /// Fills in the figures of that card, to check before saving.
    private func choose(_ line: CreditLine.ID?) {
        sameAs = line
        guard case .account(let id) = line else { return (limit, figure) = (nil, nil) }
        let known = store.ledger.sharedLimit(of: [id], on: store.today)
        (limit, figure) = (known.limit, known.left)
    }

    /// Asked the first time, and again whenever the card's own limit changes.
    private var asksAvailable: Bool {
        store.ledger.latestCheckpoint(for: .account(draft.id)) == nil || (limit ?? .zero) != draft.creditLimit
    }

    private var billDays: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(spacing: 0) {
                MenuRow(title: "Statement day", options: Array(0...31), selection: $statementDay) { $0 == 0 ? "Not set" : $0.ordinal }
                DashedLine()
                MenuRow(title: "Due day", options: Array(0...31), selection: $dueDay) { $0 == 0 ? "Not set" : $0.ordinal }
            }
            .card(padding: 14)
            Text("Both are on the card's statement. You can add them later too.").textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14)
        }
    }

    // MARK: Hide and delete

    @ViewBuilder private var removal: some View {
        VStack(spacing: 10) {
            Toggle(isOn: $draft.isHidden) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isCard ? "Hide this card" : "Hide this account").textStyle(.row).foregroundStyle(Color.textPrimary)
                    Text(isCard ? "Leaves it out of Home, lists, totals, bills and reminders" : "Leaves it out of Home, lists and totals").textStyle(.label).foregroundStyle(Color.textSecondary)
                }
            }
            .tint(.accent)
            .card(padding: 14)
            Button("Delete \(isCard ? "card" : "account")") { isDeleting = true }.buttonStyle(.pill(.blocked))
        }
    }

    private func save() throws {
        var account = draft
        var choice = LimitChoice.unchanged
        var typed = figure
        if isCard {
            guard (statementDay == 0) == (dueDay == 0) else { throw StoreError.billDaysMissing }
            account.billDays = statementDay == 0 ? nil : BillDays(statement: statementDay, due: dueDay, since: store.today)
            switch sameAs {
            case .limitGroup(let id):
                guard let group = store.ledger.groups.first(where: { $0.id == id }) else { throw StoreError.changedSince }
                (choice, typed) = (.shared(group), nil)
            case .account(let id):
                let names = [store.ledger.account(id)?.name ?? "", account.name.trimmingCharacters(in: .whitespacesAndNewlines)]
                choice = .shared(LimitGroup(name: LimitGroup.name(for: names), limit: limit ?? .zero), with: [id])
            // Sharing is changed on its own screen.
            case nil where groupID == nil:
                account.creditLimit = limit ?? .zero
                choice = .own
            case nil: typed = nil
            }
        } else if draft.group.isDebt {
            typed = typed.map { -$0 }
        }
        try store.save(account, figure: typed, limit: choice)
        router.follow(store.ledger)
        router.say(isNew ? "\(account.name) added" : "Saved")
    }
}
