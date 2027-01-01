import MoneyCore
import MoneyStorage
import SwiftUI

/// Entry screens to choose from. The others go once the user has decided.
enum EntryStyle: String, CaseIterable {
    case current, simple, steps

    var title: String {
        switch self {
        case .current: "Current"
        case .simple: "A. Simple"
        case .steps: "B. Step by step"
        }
    }

    var detail: String {
        switch self {
        case .current: "Every line with its name"
        case .simple: "One page, only what most entries need"
        case .steps: "One question at a time, then a summary"
        }
    }
}

// MARK: Both

extension EntryForm {
    /// Something only some entries need.
    struct Option: Identifiable {
        let symbol: String, title: String, value: String?, detail: String, action: () -> Void
        var id: String { title }
    }

    var options: [Option] {
        var options: [Option] = []
        func add(_ symbol: String, _ title: String, _ value: String?, _ detail: String, _ action: @escaping () -> Void) {
            options.append(Option(symbol: symbol, title: title, value: value, detail: detail, action: action))
        }
        func show(_ next: Extra) -> () -> Void { { editsNote = false; picker = nil; extra = next } }
        if draft.kind == .transfer { add("percent", "Fee", draft.fee > .zero ? draft.fee.formatted() : nil, "What the bank took for it", show(.fee)) }
        if draft.kind == .expense, isOnCard || isOnEMI, draft.repeats == nil {
            add("calendar.badge.clock", "EMI", draft.emi.flatMap { $0.count > 0 ? "\($0.count) months" : nil }, "Pay it off month by month", show(.emi))
        }
        if isNew || rule != nil, draft.kind != .refund, !isOnEMI {
            add("repeat", "Repeat", draft.repeats?.frequency.title, "Rent, salary, subscriptions", show(.repeats))
        }
        if rule == nil {
            add("camera", "Photo", photosToCome > 0 ? "Adding…" : draft.photoIDs.isEmpty ? nil : counted(draft.photoIDs.count, "photo", "photos"), "A bill or receipt") { editsNote = false; picker = .photos }
        }
        if takesCurrency { add("dollarsign", "Currency", draft.original?.formatted(), "Paid in dollars or another one", show(.currency)) }
        add("text.alignleft", "Description", draft.details.isEmpty ? nil : draft.details, "Anything longer than the note", show(.details))
        return options
    }

    var moreChoices: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("More").textStyle(.title).foregroundStyle(Color.textPrimary).frame(minHeight: 24).accessibilityAddTraits(.isHeader)
            ForEach(options) { option in
                ChoiceRow(title: option.title, detail: option.value ?? option.detail, symbol: option.symbol, color: option.value == nil ? .track : .accent, action: option.action)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var kinds: [EntryKind] { [.expense, .income, .transfer, .refund].filter { row?.kinds.contains($0) ?? true } }

    func categoryLine(chevron: Bool = false) -> some View {
        IconLine(title: category.map { store.categories.fullName(of: $0) } ?? (skipsCategory ? "No category" : nil), hint: "Choose a category",
                 isActive: active == .category, hasChevron: chevron, action: { fix(.category) }) {
            if let category { CategoryIcon(category: category, side: 40) } else { LineIcon(symbol: "square.grid.2x2") }
        }
        .accessibilityLabel("Category, \(category.map { store.categories.fullName(of: $0) } ?? "not chosen")")
        .id(Row.category)
    }

    func accountLine(_ side: LedgerEntry.Side, chevron: Bool = false) -> some View {
        let id = side == .from ? draft.accountID : draft.toAccountID, line = side == .from ? Row.from : .to, account = store.ledger.account(id)
        let prefix = draft.kind != .transfer ? side == .to ? "Pays off " : "" : side == .from ? "From " : "To "
        return IconLine(title: account.map { prefix + $0.name }, hint: side == .to ? "Where it goes" : isOnEMI ? "Choose a card" : "Choose an account",
                        detail: accountDetail(side), isActive: active == line, hasChevron: chevron, action: { fix(line) }) {
            if let account { IconTile(symbol: account.group.symbol, color: account.group.color, shape: .round).scaleEffect(40 / Metrics.rowIcon).frame(width: 40, height: 40) }
            else { LineIcon(symbol: "building.columns") }
        }
        .id(line)
    }

    var noteLine: some View {
        HStack(spacing: 14) {
            LineIcon(symbol: "pencil", isActive: editsNote)
            TextField("Note", text: $draft.note, prompt: Text("Add a note").foregroundStyle(Color.textLargeMuted))
                .textStyle(.field)
                .foregroundStyle(Color.textPrimary)
                .focused($editsNote)
                .submitLabel(.done)
                .autocorrectionDisabled()
            if !draft.note.isEmpty {
                Button { draft.note = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textLargeMuted).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear note")
            }
        }
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .onTapGesture { editsNote = true }
        .id(Row.note)
    }

    @ViewBuilder var statementText: some View {
        if let row, !row.text.isEmpty {
            Text(row.text).textStyle(.label).foregroundStyle(Color.textPrimary).lineLimit(2).multilineTextAlignment(.center)
                .accessibilityLabel("On the statement: \(row.text)")
        }
    }

    @ViewBuilder var includedQuestion: some View {
        if rule == nil {
            AlreadyInCard(kind: draft.kind, day: draft.day, fromID: draft.accountID, toID: hasTo ? draft.toAccountID : nil,
                          isInFrom: $draft.isInFromFigure, isInTo: $draft.isInToFigure)
        }
    }

    /// Opens a line from the page that shows them all.
    func fix(_ line: Row) {
        isFixing = true
        open(line)
    }
}

// MARK: A. Simple

extension EntryForm {
    var simpleLayout: some View {
        VStack(spacing: 0) {
            simpleHeader
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 12) {
                        if !editsNote {
                            VStack(spacing: 4) {
                                Button { open(.amount) } label: { BigAmount(calculator: calculator, isActive: active == .amount) }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Amount, \(calculator.isEmpty ? "not entered" : current.amount.formatted())")
                                if let amountDetail { Text(amountDetail).textStyle(.label).foregroundStyle(calculator.value == nil ? Color.danger : .accentText).multilineTextAlignment(.center) }
                                if rule == nil {
                                    LineButton(symbol: "calendar", title: draft.day.title(today: store.today), isChosen: draft.day != store.today) { picker = .day }
                                        .accessibilityLabel("Date, \(draft.day.title(today: store.today))")
                                }
                            }
                            .id(Row.amount)
                            statementText
                        }
                        VStack(spacing: 0) {
                            if !editsNote {
                                if draft.kind != .transfer { categoryLine() }
                                accountLine(.from)
                                if hasTo { accountLine(.to) }
                            }
                            noteLine
                        }
                        .padding(.horizontal, 14)
                        .card(padding: 0)
                        if editsNote { suggestions } else { moreLine; includedQuestion }
                    }
                    .padding(.horizontal, Metrics.margin)
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                .task(id: Room(row: active, height: height)) {
                    guard let active, (try? await Task.sleep(for: .milliseconds(150))) != nil else { return }
                    withAnimation { reader.scrollTo(active) }
                }
            }
            if !editsNote { bottom }
        }
    }

    private var simpleHeader: some View {
        HStack(spacing: 8) {
            if rule != nil {
                Text(title).textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
            } else {
                Menu {
                    SwiftUI.Picker("Kind of entry", selection: Binding { draft.kind } set: { change(to: $0) }) {
                        ForEach(kinds, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(isOnEMI ? title : "\(isNew ? "New" : "Edit") \(draft.kind.title.lowercased())").textStyle(.title)
                        Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textSecondary)
                    }
                    .foregroundStyle(Color.textPrimary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityHint("Changes the kind of entry")
            }
            Spacer()
            if isNew, !isOnEMI, row == nil { RoundButton(symbol: "star", label: "Quick add") { editsNote = false; picksFromBefore = true } }
            RoundButton(symbol: "xmark", label: "Close") { dismiss() }
        }
        .padding(.leading, Metrics.margin)
        .padding(.trailing, 14)
        .padding(.top, 14)
        .padding(.bottom, 2)
    }

    /// One line for everything rare. It names what was chosen there.
    private var moreLine: some View {
        let chosen = options.compactMap(\.value)
        return Button { active = nil; picker = .more } label: {
            HStack(spacing: 6) {
                Image(systemName: chosen.isEmpty ? "plus" : "checkmark").imageScale(.small)
                Text(chosen.isEmpty ? "More options" : "More: \(chosen.joined(separator: ", "))").lineLimit(1)
            }
            .textStyle(.label)
            .fontWeight(.medium)
            .foregroundStyle(chosen.isEmpty ? Color.textSecondary : .accentText)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Repeat, photo, currency and description")
    }
}

// MARK: B. Step by step

extension EntryForm {
    private enum Step: Int { case amount, choice, check }

    private var step: Step {
        switch active {
        case .amount: .amount
        case .category, .from, .to: .choice
        case .note, nil: .check
        }
    }

    var stepsLayout: some View {
        VStack(spacing: 0) {
            stepsHeader
            switch step {
            case .amount: amountStep.transition(.opacity)
            case .choice: choiceStep.transition(.opacity)
            case .check: checkStep.transition(.opacity)
            }
        }
    }

    private var stepsHeader: some View {
        HStack {
            if let back {
                RoundButton(symbol: "chevron.left", label: "Back", action: back)
            } else if isNew, !isOnEMI, row == nil {
                RoundButton(symbol: "star", label: "Quick add") { picksFromBefore = true }
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
            Spacer()
            if isNew, !isFixing {
                HStack(spacing: 6) {
                    ForEach(0..<3) { Capsule().fill($0 <= step.rawValue ? Color.accentText : .tick).frame(width: $0 == step.rawValue ? 24 : 8, height: 6) }
                }
                .accessibilityElement()
                .accessibilityLabel("Step \(step.rawValue + 1) of 3")
            } else {
                Text(title).textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
            }
            Spacer()
            RoundButton(symbol: "xmark", label: "Close") { dismiss() }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    /// To the summary while something in it is being changed, and otherwise one step back.
    private var back: (() -> Void)? {
        switch step {
        case .amount: isFixing ? { (active, isFixing) = (nil, false) } : nil
        case .choice where active == .category && openedCategory != nil: { openedCategory = nil }
        case .choice: isFixing ? { (active, isFixing) = (nil, false) } : { active = .amount }
        case .check where editsNote: { editsNote = false }
        case .check: isNew && row == nil ? { isFixing = false; active = draft.kind == .transfer ? .to : .category } : nil
        }
    }

    /// What is filled in already, such as by Quick add. The other steps are not in view here.
    private var known: String? {
        let name = draft.kind == .transfer ? store.ledger.account(draft.toAccountID).map { "To \($0.name)" } : category.map { store.categories.fullName(of: $0) }
        let parts = [draft.note, name ?? ""].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private var amountStep: some View {
        VStack(spacing: 0) {
            if rule == nil {
                KindTabs(kinds: kinds, selection: Binding { draft.kind } set: { change(to: $0) }).padding(.horizontal, Metrics.margin).padding(.top, 4)
            }
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                Text(isOnEMI ? "Full price" : draft.kind == .expense ? "How much did you spend?" : draft.kind == .transfer ? "How much did you move?" : "How much did you get?")
                    .textStyle(.body).foregroundStyle(Color.textSecondary)
                BigAmount(calculator: calculator, isActive: true, size: 60)
                Text(amountDetail ?? known ?? " ").textStyle(.label)
                    .foregroundStyle(calculator.value == nil ? Color.danger : amountDetail == nil ? .textSecondary : .accentText)
                    .multilineTextAlignment(.center).lineLimit(3)
            }
            .padding(.horizontal, Metrics.margin)
            Spacer(minLength: 0)
            Keypad(calculator: $calculator).padding(.horizontal, 14)
            SaveButton(title: current.amount > .zero ? isFixing ? "Done" : "Next" : "Enter an amount", isEnabled: current.amount > .zero, problem: $problem) {
                (active, isFixing) = (nextRow, isFixing && nextRow != nil)
            }
        }
    }

    private var choiceStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text(current.amount.formatted()).textStyle(.bigNumber).foregroundStyle(Color.textPrimary).lineLimit(1).minimumScaleFactor(0.5)
                Text([draft.kind.title, store.ledger.account(draft.accountID)?.name].compactMap(\.self).joined(separator: " from "))
                    .textStyle(.body).foregroundStyle(Color.textSecondary).opacity(draft.kind == .income || draft.kind == .refund ? 0 : 1)
            }
            switch active {
            case .category:
                CategoryPicker(kind: draft.kind.categoryKind ?? .expense, selected: draft.categoryID, opened: $openedCategory, shrinks: true, limit: 900) { id in
                    (draft.categoryID, skipsCategory) = (id, id == nil)
                    (active, isFixing) = (nextRow, false)
                } onCreate: { category in
                    (newCategoryID, newCategory) = (category.id, category)
                }
            case .from:
                AccountPicker(title: draft.kind == .transfer ? "From" : isOnEMI ? "Card" : "Account", selected: draft.accountID, excluded: nil, onlyCards: isOnEMI, shrinks: true, limit: 900) { id in
                    (draft.accountID, choseAccount) = (id, true)
                    if draft.toAccountID == id { draft.toAccountID = nil }
                    (active, isFixing) = (nextRow, false)
                }
            default:
                AccountPicker(title: "Where does it go?", selected: draft.toAccountID, excluded: draft.accountID, only: paysLoan ? Set(store.loanAccounts.map(\.id)) : nil, shrinks: true, limit: 900) {
                    draft.toAccountID = $0
                    (active, isFixing) = (nextRow, false)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 8)
    }

    private var checkStep: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 20) {
                    if !editsNote { summary; statementText }
                    noteLine.padding(.horizontal, 14).card(padding: 0)
                    if editsNote {
                        suggestions
                    } else {
                        VStack(spacing: 0) {
                            accountLine(.from, chevron: true)
                            if hasTo { accountLine(.to, chevron: true) }
                            if rule == nil {
                                IconLine(title: draft.day.title(today: store.today), hint: "", hasChevron: true, action: { picker = .day }) { LineIcon(symbol: "calendar") }
                                    .accessibilityLabel("Date, \(draft.day.title(today: store.today))")
                            }
                        }
                        .padding(.horizontal, 14)
                        .card(padding: 0)
                        includedQuestion
                        optionButtons
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            if !editsNote { saveButtons }
        }
    }

    /// What it is, large, as on a receipt.
    private var summary: some View {
        VStack(spacing: 6) {
            Button { fix(draft.kind == .transfer ? .to : .category) } label: {
                if let category { CategoryIcon(category: category, side: 72) } else { IconTile(symbol: draft.kind.symbol, color: draft.kind.color, shape: .round).scaleEffect(72 / Metrics.rowIcon).frame(width: 72, height: 72) }
            }
            .accessibilityHidden(true)
            Button { fix(.amount) } label: {
                Text(current.amount.formatted()).textStyle(.bigNumber).foregroundStyle(Color.textPrimary).lineLimit(1).minimumScaleFactor(0.5)
            }
            .accessibilityHint("Changes the amount")
            if draft.kind == .transfer {
                Text("Transfer").textStyle(.title).foregroundStyle(Color.textSecondary)
            } else {
                Button { fix(.category) } label: {
                    Text(category.map { store.categories.fullName(of: $0) } ?? (skipsCategory ? "No category" : "Choose a category"))
                        .textStyle(.title).foregroundStyle(category == nil && !skipsCategory ? Color.accentText : .textSecondary)
                }
                .accessibilityHint("Changes the category")
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private var optionButtons: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(options) { option in
                Button(action: option.action) {
                    VStack(spacing: 6) {
                        Image(systemName: option.symbol).font(.system(size: 17, weight: .medium))
                            .foregroundStyle(option.value == nil ? Color.textPrimary : .onAccent)
                            .frame(width: 48, height: 48).background(option.value == nil ? Color.track : .accent, in: Circle())
                        Text(option.value ?? option.title).textStyle(.caption).foregroundStyle(option.value == nil ? Color.textSecondary : .accentText).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.value.map { "\(option.title), \($0)" } ?? option.title)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

// MARK: Parts

/// The amount as the largest thing on the page, with a cursor while it is typed.
struct BigAmount: View {
    let calculator: Calculator
    let isActive: Bool
    var size: CGFloat = 52

    var body: some View {
        HStack(spacing: 4) {
            Text("₹\(calculator.display)")
                .font(.system(size: size, weight: .bold).monospacedDigit()).tracking(-1.4)
                .foregroundStyle(calculator.isEmpty ? Color.textLargeMuted : .textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            if isActive { Capsule().fill(Color.accentText).frame(width: 3, height: size * 0.8) }
        }
        .frame(maxWidth: .infinity, minHeight: size * 1.2)
        .contentShape(Rectangle())
    }
}

/// Quiet round icon in front of a line that has nothing chosen, or never has a picture of its own.
struct LineIcon: View {
    let symbol: String
    var isActive = false

    var body: some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(isActive ? Color.accentText : .textSecondary)
            .frame(width: 40, height: 40).background(Color.track, in: Circle()).accessibilityHidden(true)
    }
}

/// A line that needs no name, because its picture and text say what it is.
struct IconLine<Icon: View>: View {
    let title: String?
    let hint: String
    var detail: String?
    var isActive = false
    var hasChevron = false
    let action: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    Text(title ?? hint).textStyle(.field).fontWeight(title == nil ? .regular : .medium)
                        .foregroundStyle(isActive ? Color.accentText : title == nil ? .textLargeMuted : .textPrimary).lineLimit(2).multilineTextAlignment(.leading)
                    if let detail { Text(detail).textStyle(.label).foregroundStyle(Color.textSecondary).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 0)
                if hasChevron { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.tick) }
            }
            .padding(.vertical, 8)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
