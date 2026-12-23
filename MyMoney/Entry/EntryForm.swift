import MoneyCore
import MoneyStorage
import PhotosUI
import SwiftUI

/// Adds or changes an expense, income, transfer, refund or something bought on EMI.
struct EntryForm: View {
    private enum Picker { case category, from, to, day, photos }
    private enum Extra: String, Identifiable { case details, fee, emi, repeats, currency; var id: Self { self } }

    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    let isNew: Bool
    /// Set when it changes what a repeating entry adds from now on.
    private var rule: RepeatRule?
    /// The account whose statement the entry comes from.
    private var statementID: UUID?
    /// The row it comes from, and those that can follow.
    @State private var row: Statement.Row?
    @State private var waiting: [Statement.Row] = []
    private let original: EntryDraft
    @State private var draft: EntryDraft
    @State private var calculator: Calculator
    /// The amount as Copy or Quick add filled it in. Anything else was typed by the user.
    @State private var filledIn: Calculator?
    @State private var picksFromBefore = false
    @State private var choseAccount: Bool
    /// The user chose to save without a category.
    @State private var skipsCategory: Bool
    @State private var openedCategory: MoneyCategory?
    @State private var picker: Picker?
    @State private var extra: Extra?
    @State private var usesCamera = false
    @State private var choosesPhotos = false
    @State private var chosenPhotos: [PhotosPickerItem] = []
    /// Photos that are still being made ready.
    @State private var photosToCome = 0
    @State private var newCategory: MoneyCategory?
    @State private var newCategoryID: UUID?
    @State private var notes = NoteIndex(uses: [])
    @State private var problem: String?
    @State private var height: CGFloat = 0
    @FocusState private var editsNote: Bool

    init(_ draft: EntryDraft, isNew: Bool) {
        self.isNew = isNew
        original = draft
        _draft = State(initialValue: draft)
        // A new entry that has an amount already is a copy.
        let isCopy = isNew && draft.amount > .zero, calculator = Calculator(draft.amount, isReplacedByTyping: isCopy)
        _calculator = State(initialValue: calculator)
        _filledIn = State(initialValue: isCopy ? calculator : nil)
        _choseAccount = State(initialValue: !isNew || isCopy)
        _skipsCategory = State(initialValue: (!isNew || isCopy) && draft.categoryID == nil)
    }

    init(changing rule: RepeatRule, in ledger: Ledger) {
        self.init(ledger.draft(editing: rule), isNew: false)
        self.rule = rule
    }

    /// Adds what a statement has and the app doesn't. `waiting` can be added right after it.
    init(adding row: Statement.Row, then waiting: [Statement.Row], accountID: UUID, in ledger: Ledger) {
        let draft = ledger.draft(row, as: ledger.kind(of: row, accountID: accountID), accountID: accountID)
        self.init(draft, isNew: true)
        statementID = accountID
        _row = State(initialValue: row)
        _waiting = State(initialValue: waiting)
        // Unlike a copy, nobody has chosen a category yet.
        _skipsCategory = State(initialValue: false)
    }

    private var current: EntryDraft {
        var current = draft
        current.amount = calculator.value ?? .zero
        return current
    }
    private var entry: LedgerEntry? { try? store.entry(from: current) }
    private var isOnEMI: Bool { draft.emi != nil }
    /// Something on EMI, transfers and what repeats are always in rupees.
    private var takesCurrency: Bool {
        rule == nil && draft.kind != .transfer && !isOnEMI && (isNew || store.ledger.entries.first { $0.id == draft.id }?.isInstalment != true)
    }
    private var isOnCard: Bool { store.ledger.account(draft.accountID)?.group == .creditCard }
    private var category: MoneyCategory? { draft.categoryID.flatMap { store.categories[$0] } }

    private var title: String { rule != nil ? "Edit repeat" : "\(isNew ? "New" : "Edit") \(isOnEMI ? "EMI purchase" : "entry")" }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: title, extra: isNew && !isOnEMI && row == nil ? ("star", "Quick add", { editsNote = false; picksFromBefore = true }) : nil)
            ScrollView {
                VStack(spacing: 14) {
                    // Hidden while typing a note, to leave room for suggestions.
                    if !editsNote {
                        if rule == nil { SegmentedPill(options: row?.kinds ?? EntryKind.offered, selection: Binding { draft.kind } set: { change(to: $0) }) { $0.title } }
                        Spacer(minLength: 0)
                    }
                    VStack(spacing: 6) {
                        KeypadAmount(calculator: calculator)
                        Text(outcome).textStyle(.label).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                    }
                    if !editsNote { Spacer(minLength: 0) }
                    if let row, !row.text.isEmpty {
                        Text(row.text).textStyle(.body).foregroundStyle(Color.textPrimary).lineLimit(2).multilineTextAlignment(.center)
                            .accessibilityLabel("On the statement: \(row.text)")
                    }
                    chips
                    noteField
                    if editsNote {
                        suggestions
                    } else if rule == nil {
                        AlreadyInCard(day: draft.day, fromID: draft.accountID, toID: draft.kind == .transfer ? draft.toAccountID : nil,
                                      isInFrom: $draft.isInFromFigure, isInTo: $draft.isInToFigure)
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 4)
                .frame(minHeight: height, alignment: .top)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            if !editsNote {
                Keypad(calculator: $calculator).padding(.horizontal, Metrics.margin)
                saveButtons
            }
        }
        .animation(.snappy(duration: 0.25), value: editsNote)
        .floatingSheet(isPresented: Binding { picker != nil } set: { if !$0 { picker = nil } }) { pickerContent }
        .onChange(of: picker) { if picker == .category { openedCategory = nil } }
        .sheet(item: $extra) { extra in
            Group {
                switch extra {
                case .details: DetailsForm(text: $draft.details)
                case .fee: FeeForm(fee: $draft.fee)
                case .currency:
                    CurrencyForm(current, in: store.ledger) { original, rupees in
                        draft.original = original
                        if let rupees { calculator = Calculator(rupees) }
                    }
                case .emi: EMITermsForm(draft: current) { draft.emi = $0 }
                case .repeats:
                    RepeatForm(buttonTitle: "Done", after: rule == nil ? max(draft.day, store.today) : store.today, next: next,
                               onNone: rule == nil && draft.repeats != nil ? { draft.repeats = nil } : nil, onDone: { draft.repeats = $0 }, terms: draft.repeats ?? RepeatTerms())
                }
            }
            .appSheet()
            .presentationDetents([.emi, .repeats, .currency].contains(extra) ? [.large] : [.medium, .large])
        }
        .sheet(item: $newCategory, onDismiss: pickNewCategory) { CategoryForm($0, isNew: true).appSheet() }
        .fullScreenCover(isPresented: $usesCamera) { Camera { photo in Task { await add([photo]) } }.ignoresSafeArea() }
        .photosPicker(isPresented: $choosesPhotos, selection: $chosenPhotos, maxSelectionCount: max(1, LedgerEntry.mostPhotos - draft.photoIDs.count), matching: .images)
        .onChange(of: chosenPhotos) { addChosenPhotos() }
        .sheet(isPresented: $picksFromBefore) { QuickAddView(onPick: fill).appSheet() }
        .showsMessages()
        .interactiveDismissDisabled(current != original)
        .task(id: store.ledger.activity.count) {
            let entries = store.ledger.activity
            notes = await Task.detached { NoteIndex(entries: entries) }.value
        }
        .onChange(of: draft) { problem = nil }
        .onChange(of: calculator) { problem = nil }
        .onChange(of: draft.day) {
            resetTicks()
            if rule == nil, let next = draft.repeats?.next, next <= draft.day { draft.repeats?.next = nil }
        }
        .onChange(of: draft.accountID) { resetTicks() }
        .onChange(of: draft.toAccountID) { resetTicks() }
    }

    // MARK: Amount

    private var outcome: String {
        guard takesCurrency, let original = draft.original, current.amount > .zero else { return outcomeInRupees }
        let paid = original.text(for: current.amount)
        return outcomeInRupees == " " ? paid : "\(paid)\n\(outcomeInRupees)"
    }

    private var outcomeInRupees: String {
        guard let terms = draft.repeats else { return outcomeNow }
        let next = "Next one: \(next(terms).title(today: store.today))"
        if rule != nil { return "\(next)\nEarlier ones stay as they are" }
        return outcomeNow == " " ? next : "\(outcomeNow)\n\(next)"
    }

    /// The day of the next one if it repeats like this.
    private func next(_ terms: RepeatTerms) -> Day {
        rule.map { $0.changed(to: $0.entry, terms, today: store.today).next } ?? terms.first(after: draft.day, today: store.today)
    }

    private var outcomeNow: String {
        if let terms = draft.emi, terms.count > 0, current.amount > .zero, draft.accountID != nil {
            do { return store.outcomeText(of: try store.plan(from: current)) } catch { return error.localizedDescription }
        }
        if let entry {
            let sides: [LedgerEntry.Side] = entry.kind == .transfer ? [.from, .to] : [.from]
            return sides.compactMap { store.outcomeText(of: entry, $0) }.joined(separator: "\n")
        }
        guard calculator.isEmpty, let account = store.ledger.account(draft.accountID) else { return " " }
        return store.figureText(for: account).map { "\(account.name): \($0)" } ?? " "
    }

    private func change(to kind: EntryKind) {
        draft.kind = kind
        if category?.kind != kind.categoryKind { draft.categoryID = nil }
        skipsCategory = false
        if kind != .expense { draft.emi = nil }
        if kind == .refund { draft.repeats = nil }
        if let row, let statementID {
            // A transfer can go into this account, so it changes sides.
            let sides = store.ledger.draft(row, as: kind, accountID: statementID)
            (draft.accountID, draft.toAccountID) = (sides.accountID, sides.toAccountID)
        } else if !choseAccount {
            draft.accountID = store.ledger.draft(kind, on: draft.day).accountID
        }
        if draft.toAccountID == draft.accountID { draft.toAccountID = nil }
    }

    /// Everything but the day, and an amount or repeat the user chose already.
    private func fill(from entry: EntryTemplate) {
        let hasTyped = !calculator.isEmpty && calculator != filledIn
        var next = store.ledger.draft(entry, on: draft.day, categories: store.categories)
        next.repeats = next.kind == .refund ? nil : draft.repeats
        if hasTyped { next.original = draft.original }
        next.photoIDs = draft.photoIDs
        (draft, choseAccount, skipsCategory) = (next, true, entry.categoryID == nil)
        guard !hasTyped else { return }
        calculator = Calculator(entry.amount, isReplacedByTyping: true)
        filledIn = calculator
    }

    /// An answer belongs to one account and day. Going back to the saved ones brings the saved answer back.
    private func resetTicks() {
        let isSameDay = draft.day == original.day
        draft.isInFromFigure = isSameDay && draft.accountID == original.accountID && original.isInFromFigure
        draft.isInToFigure = isSameDay && draft.toAccountID == original.toAccountID && original.isInToFigure
    }

    // MARK: Category, account, day and more

    private var chips: some View {
        ChipRow {
            if draft.kind != .transfer {
                ChipButton(icon: category == nil ? "square.grid.2x2" : nil,
                           title: category.map { "\(store.categories.emoji(for: $0) ?? "") \($0.name)".trimmingCharacters(in: .whitespaces) }
                               ?? (skipsCategory ? "No category" : "Category"),
                           isChosen: category != nil) { pick(.category) }
                    .accessibilityLabel(category.map { "Category, \(store.categories.fullName(of: $0))" } ?? (skipsCategory ? "No category" : "Category"))
            }
            accountChip(draft.accountID, side: .from)
            if draft.kind == .transfer { accountChip(draft.toAccountID, side: .to) }
            if draft.kind == .expense, isOnCard || isOnEMI, draft.repeats == nil { emiChip }
            if rule == nil {
                ChipButton(icon: "calendar", title: draft.day.title(today: store.today)) { pick(.day) }
                    .accessibilityLabel("Date, \(draft.day.title(today: store.today))")
            }
            if isNew || rule != nil, draft.kind != .refund, !isOnEMI {
                ChipButton(icon: "repeat", title: draft.repeats?.frequency.title ?? "Repeat", isChosen: draft.repeats != nil) { extra = .repeats }
                    .accessibilityLabel(draft.repeats.map { "Repeats, \($0.frequency.title)" } ?? "Repeat")
            }
            if draft.kind == .transfer {
                ChipButton(icon: "percent", title: draft.fee > .zero ? "Fee \(draft.fee.formatted())" : "Fee", isChosen: draft.fee > .zero) { extra = .fee }
            }
            ChipButton(icon: "text.alignleft", title: draft.details.isEmpty ? "Description" : "Description added", isChosen: !draft.details.isEmpty) { extra = .details }
            if rule == nil {
                ChipButton(icon: "camera", title: photosToCome > 0 ? "Adding…" : draft.photoIDs.isEmpty ? "Photo" : counted(draft.photoIDs.count, "photo", "photos"),
                           isChosen: !draft.photoIDs.isEmpty) { pick(.photos) }
                    .disabled(photosToCome > 0)
            }
            if takesCurrency {
                ChipButton(icon: "dollarsign.circle", title: draft.original?.formatted() ?? "Currency", isChosen: draft.original != nil) { extra = .currency }
                    .accessibilityLabel(draft.original.map { "Paid in another currency, \($0.formatted())" } ?? "Another currency")
            }
        }
    }

    private func accountChip(_ id: UUID?, side: LedgerEntry.Side) -> some View {
        let account = store.ledger.account(id)
        let prefix = draft.kind != .transfer ? "" : side == .from ? "From " : "To "
        return ChipButton(icon: account?.group.symbol ?? "building.columns", title: account.map { prefix + $0.name } ?? (side == .from ? "Account" : "To"),
                          isChosen: account != nil) { pick(side == .from ? .from : .to) }
            .accessibilityLabel("\(prefix.isEmpty ? "Account" : prefix.trimmingCharacters(in: .whitespaces)), \(account?.name ?? "not chosen")")
    }

    private var emiChip: some View {
        let count = draft.emi?.count ?? 0
        return ChipButton(icon: "calendar.badge.clock", title: count > 0 ? "\(count) months" : isOnEMI ? "Months" : "EMI", isChosen: count > 0) { extra = .emi }
            .accessibilityLabel(count > 0 ? "EMI, \(count) months" : "EMI")
    }

    private func pick(_ next: Picker) {
        editsNote = false
        picker = next
    }

    @ViewBuilder private var pickerContent: some View {
        switch picker {
        case .category:
            CategoryPicker(kind: draft.kind.categoryKind ?? .expense, selected: draft.categoryID, opened: $openedCategory) { id in
                (draft.categoryID, skipsCategory) = (id, id == nil)
                picker = nil
            } onCreate: { category in
                picker = nil
                (newCategoryID, newCategory) = (category.id, category)
            }
        case .from:
            AccountPicker(title: draft.kind == .transfer ? "From" : isOnEMI ? "Card" : "Account", selected: draft.accountID, excluded: nil, onlyCards: isOnEMI) { id in
                (draft.accountID, choseAccount) = (id, true)
                if draft.toAccountID == id { draft.toAccountID = nil }
                picker = nil
            }
        case .to:
            AccountPicker(title: "To", selected: draft.toAccountID, excluded: draft.accountID) { draft.toAccountID = $0; picker = nil }
        case .day: DayPicker(day: draft.day) { draft.day = $0; picker = nil }
        case .photos:
            PhotoChoices(photoIDs: draft.photoIDs, onCamera: openCamera, onLibrary: { (picker, choosesPhotos) = (nil, true) }) { id in
                draft.photoIDs.removeAll { $0 == id }
            }
        case nil: EmptyView()
        }
    }

    /// A category made from here is chosen right away.
    private func pickNewCategory() {
        guard let id = newCategoryID else { return }
        newCategoryID = nil
        if store.categories[id]?.kind == draft.kind.categoryKind { draft.categoryID = id } else { picker = .category }
    }

    // MARK: Photos

    private func openCamera() {
        picker = nil
        if Camera.isAllowed { usesCamera = true } else { router.say("Allow the camera in the Settings app, under MyMoney", isProblem: true) }
    }

    private func addChosenPhotos() {
        guard !chosenPhotos.isEmpty else { return }
        let chosen = chosenPhotos
        chosenPhotos = []
        photosToCome += chosen.count
        Task {
            var files: [Data] = []
            // One that is only in iCloud is downloaded first.
            for item in chosen { if let file = try? await item.loadTransferable(type: Data.self) { files.append(file) } }
            photosToCome -= chosen.count
            await add(files, of: chosen.count)
        }
    }

    private func add(_ files: [Data], of count: Int = 1) async {
        let entryID = draft.id
        photosToCome += count
        let ids = await store.addPhotos(files)
        photosToCome -= count
        // The form may show the next entry by now.
        guard draft.id == entryID else { return }
        draft.photoIDs = Array((draft.photoIDs + ids).prefix(LedgerEntry.mostPhotos))
        if ids.count < count { router.say(count == 1 ? "This photo couldn't be read" : "\(count - ids.count) of \(count) photos couldn't be read", isProblem: true) }
    }

    // MARK: Note

    private var noteField: some View {
        HStack {
            TextField("Note", text: $draft.note, prompt: Text("Note").foregroundStyle(Color.textSecondary))
                .textStyle(.body)
                .foregroundStyle(Color.textPrimary)
                .focused($editsNote)
                .submitLabel(.done)
                .autocorrectionDisabled()
            if !draft.note.isEmpty {
                Button { draft.note = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textLargeMuted).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Clear note")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, draft.note.isEmpty ? 16 : 4)
        .frame(minHeight: Metrics.buttonHeight)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(editsNote ? Color.accentText : .cardBorder))
    }

    /// Fills the note only, never the category, account or amount.
    @ViewBuilder private var suggestions: some View {
        let found = notes.suggestions(for: draft.note)
        if !found.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("From your notes").textStyle(.label).foregroundStyle(Color.textSecondary)
                NoteSuggestionList(suggestions: found) { draft.note = $0; editsNote = false }
            }
        }
    }

    // MARK: Saving

    /// The next thing to fill in, or nil when the entry can be saved.
    private var missing: (title: String, fix: (() -> Void)?)? {
        if photosToCome > 0 { return ("Adding the photo…", nil) }
        if current.amount <= .zero { return (isOnEMI ? "Enter the full price" : "Enter an amount", nil) }
        if draft.accountID == nil { return (isOnEMI ? "Choose a card" : "Choose an account", { picker = .from }) }
        if draft.kind == .transfer { return draft.toAccountID == nil ? ("Choose where it goes", { picker = .to }) : nil }
        if draft.emi?.count == 0 { return ("Choose the months", { extra = .emi }) }
        return draft.categoryID == nil && !skipsCategory ? ("Choose a category", { picker = .category }) : nil
    }

    @ViewBuilder private var saveButtons: some View {
        if let missing {
            SaveButton(title: missing.title, isEnabled: missing.fix != nil, problem: $problem) { missing.fix?() }
        } else {
            SaveButton(title: "Save", problem: $problem, other: another) {
                try save()
                dismiss()
            }
        }
    }

    /// Saves and goes on with the next one, here without closing the form.
    private var another: (title: String, action: () throws -> Void)? {
        guard isNew else { return nil }
        guard row != nil else { return ("Save, add more", { try save(); startAgain() }) }
        return waiting.isEmpty ? nil : ("Save, next", { try save(); goOn() })
    }

    private func save() throws {
        if let rule {
            let undo = store.undo(ofRepeat: rule.id)
            try store.save(store.repeatRule(from: current))
            return router.say("Changed") { try? undo() }
        }
        let undo = store.undo(of: draft.id)
        if isOnEMI { try store.save(store.plan(from: current)) } else { try store.save(store.entry(from: current), repeating: draft.repeats) }
        router.say(isNew ? "\(current.amount.formatted()) saved" : "Changed") { try? undo() }
    }

    private func goOn() {
        guard let statementID, !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        let nextDraft = store.ledger.draft(next, as: store.ledger.kind(of: next, accountID: statementID), accountID: statementID)
        (row, draft, calculator, filledIn, skipsCategory) = (next, nextDraft, Calculator(nextDraft.amount), nil, false)
    }

    /// The same kind, account and day, because several spends are often added in one go.
    private func startAgain() {
        var next = EntryDraft(kind: draft.kind, day: draft.day)
        (next.accountID, next.toAccountID, next.emi) = (draft.accountID, draft.toAccountID, isOnEMI ? EMITerms() : nil)
        (draft, calculator, filledIn, skipsCategory) = (next, Calculator(), nil, false)
    }
}

private struct DetailsForm: View {
    @Binding var text: String
    @FocusState private var isEditing: Bool

    var body: some View {
        FormSheet(title: "Description", buttonTitle: "Done", edited: [], save: {}) {
            FormField(label: "Anything you want to remember") {
                TextField("", text: $text, prompt: Text("Such as who was there").foregroundStyle(Color.textSecondary), axis: .vertical)
                    .textStyle(.body)
                    .lineLimit(3...10)
                    .focused($isEditing)
                    .accessibilityLabel("Description")
            }
        }
        .onAppear { isEditing = true }
    }
}

private struct FeeForm: View {
    @Binding var fee: Money

    var body: some View {
        FormSheet(title: "Transfer fee", buttonTitle: "Done", edited: [], save: {}) {
            MoneyField(label: "Fee", hint: "Taken from the account you send from. It counts as spending.",
                       startsEditing: true, amount: Binding { fee > .zero ? fee : nil } set: { fee = $0 ?? .zero })
        }
    }
}

/// Asked only when an entry is dated the day a figure was confirmed.
struct AlreadyInCard: View {
    @Environment(MoneyStore.self) private var store
    let day: Day
    let fromID: UUID?
    var toID: UUID?
    @Binding var isInFrom: Bool
    @Binding var isInTo: Bool

    var body: some View {
        let sides = [(fromID, $isInFrom), (toID, $isInTo)].compactMap { id, isIn in question(id).map { (text: $0, isIn: isIn) } }
        if !sides.isEmpty {
            VStack(spacing: 0) {
                ForEach(sides, id: \.text.title) { side in
                    CheckRow(title: side.text.title, detail: side.text.detail, isOn: side.isIn.wrappedValue) { side.isIn.wrappedValue.toggle() }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .card(padding: 0)
        }
    }

    private func question(_ id: UUID?) -> (title: String, detail: String)? {
        guard let account = store.ledger.account(id), store.asksIfIncluded(accountID: account.id, day: day),
              let checkpoint = store.ledger.decidingCheckpoint(for: account.id) else { return nil }
        let when = switch day.days(until: store.today) {
        case 0: "today"
        case 1: "yesterday"
        default: "on \(day.title(today: store.today))"
        }
        let amount = account.group.isDebt ? -checkpoint.amount : checkpoint.amount
        return ("Already in \(store.title(for: checkpoint.target))'s \(account.group == .creditCard ? "limit" : "balance")",
                "Tick if the \(amount.formatted()) you set \(when) had it")
    }
}
