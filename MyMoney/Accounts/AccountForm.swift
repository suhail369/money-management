import MoneyCore
import MoneyStorage
import SwiftUI

/// Adds or edits a bank account, card or anything else that holds money.
struct AccountForm: View {
    private enum Sharing: Hashable { case own, shared }

    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    private let isNew: Bool
    @State private var draft: Account
    @State private var limit: Money?
    /// Balance, or available limit. Nil when left empty.
    @State private var figure: Money?
    @State private var sharing: Sharing
    @State private var groupID: UUID?
    @State private var newGroup = LimitGroup(name: "", limit: .zero)
    @State private var newGroupLimit: Money?
    /// The other cards ticked for the shared limit. Nil until one is tapped.
    @State private var sharedWith: Set<UUID>?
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
        _sharing = State(initialValue: draft.limitGroupID == nil ? .own : .shared)
        _groupID = State(initialValue: draft.limitGroupID)
        _statementDay = State(initialValue: draft.billDays?.statement ?? 0)
        _dueDay = State(initialValue: draft.billDays?.due ?? 0)
    }

    private var isCard: Bool { draft.group == .creditCard }
    private var kinds: [AccountGroup] {
        if isNew { return [.bank, .creditCard] + AccountGroup.bankKinds.dropFirst() }
        return isCard ? [.creditCard] : AccountGroup.bankKinds
    }

    var body: some View {
        FormSheet(title: "\(isNew ? "Add" : "Edit") \(isCard ? "card" : "account")", buttonTitle: "Save",
                  edited: [draft, limit, figure, sharing, groupID, newGroup, newGroupLimit, sharedWith, statementDay, dueDay], save: save) {
            FormField(label: "Name") {
                TextField("", text: $draft.name, prompt: Text(isCard ? "Such as Travel Card" : "Such as Main Bank").foregroundStyle(Color.textSecondary))
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Name")
            }
            if kinds.count > 1 {
                ChipRow {
                    ForEach(kinds, id: \.self) { kind in
                        ChoiceChip(symbol: kind.symbol, title: kind.title, isSelected: draft.group == kind) { draft.group = kind }
                    }
                }
            }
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
    }

    private var balanceField: some View {
        MoneyField(label: draft.group.isDebt ? "Amount you owe now" : "Balance now",
                   hint: "Copy it from your bank app. Leave empty to set it later.", amount: $figure)
    }

    // MARK: Card limit

    @ViewBuilder private var cardLimit: some View {
        SegmentedPill(options: [Sharing.own, .shared], selection: $sharing) { $0 == .own ? "Own limit" : "Shared limit" }
        switch sharing {
        case .own:
            LimitFields(limit: $limit, available: $figure, asksAvailable: asksAvailable, target: draft.limitGroupID == nil ? .account(draft.id) : nil)
        case .shared:
            let groups = store.ledger.groups
            if !groups.isEmpty {
                ChipRow {
                    ForEach(groups) { group in
                        ChoiceChip(title: "\(group.name), \(group.limit.formatted())", isSelected: groupID == group.id) { choose(group.id) }
                    }
                    ChoiceChip(symbol: "plus", title: "New shared limit", isSelected: chosenGroup == nil) { choose(nil) }
                }
            }
            if let group = chosenGroup {
                if group.id == draft.limitGroupID { FigureField(target: .limitGroup(group.id)) }
            } else {
                FormField(label: "Name for the shared limit") {
                    TextField("", text: $newGroup.name, prompt: Text("Such as the bank's name").foregroundStyle(Color.textSecondary))
                        .textInputAutocapitalization(.words).autocorrectionDisabled().accessibilityLabel("Name for the shared limit")
                }
                LimitFields(limit: $newGroupLimit, available: $figure, asksAvailable: true)
            }
            let others = store.ledger.accounts.filter { $0.group == .creditCard && $0.id != draft.id }
            if others.isEmpty {
                Text("You have no other card yet. When you add one, you can tick it here.").textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14)
            } else {
                let members = Set(others.filter { $0.limitGroupID != nil && $0.limitGroupID == chosenGroup?.id }.map(\.id))
                CardTicks(title: "Which other cards share it?", cards: others, groupID: chosenGroup?.id, chosen: sharedWith ?? members) { sharedWith = $0 }
            }
        }
    }

    private var chosenGroup: LimitGroup? { store.ledger.groups.first { $0.id == groupID } }
    /// Each limit starts with the cards already on it.
    private func choose(_ id: UUID?) { (groupID, sharedWith) = (id, nil) }

    /// Asked the first time, and again whenever the card's own limit changes.
    private var asksAvailable: Bool {
        let old = draft.limitGroupID == nil ? draft.creditLimit : .zero
        return store.ledger.latestCheckpoint(for: .account(draft.id)) == nil || (limit ?? .zero) != old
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
            switch sharing {
            case .own:
                account.creditLimit = limit ?? .zero
                choice = .own
            case .shared:
                if let chosenGroup {
                    choice = .shared(chosenGroup, with: sharedWith)
                    typed = nil
                } else {
                    var group = newGroup
                    group.limit = newGroupLimit ?? .zero
                    choice = .shared(group, with: sharedWith)
                }
            }
        } else if draft.group.isDebt {
            typed = typed.map { -$0 }
        }
        try store.save(account, figure: typed, limit: choice)
        // The page of a card moves when it starts or stops sharing a limit.
        if isCard, !isNew, store.ledger.account(account.id)?.limitGroupID != draft.limitGroupID { router.path = router.path.filter { $0 == .arrange } }
        router.say(isNew ? "\(account.name) added" : "Saved")
    }
}
