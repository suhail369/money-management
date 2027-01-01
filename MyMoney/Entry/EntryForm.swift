import MoneyCore
import MoneyStorage
import PhotosUI
import SwiftUI

/// Adds or changes an expense, income, transfer, refund or something bought on EMI.
struct EntryForm: View {
    /// The line that is being filled in, with its keypad or choices at the bottom.
    enum Row { case amount, category, from, to, note }
    struct Room: Hashable { let row: Row?, height: CGFloat }
    enum Picker { case day, photos, more }
    enum Extra: String, Identifiable { case details, fee, emi, repeats, currency; var id: Self { self } }

    @Environment(MoneyStore.self) var store
    @Environment(Router.self) var router
    @Environment(\.dismiss) var dismiss
    @Environment(\.dynamicTypeSize) var typeSize

    let isNew: Bool
    /// Set when it changes what a repeating entry adds from now on.
    var rule: RepeatRule?
    /// The account whose statement the entry comes from.
    var statementID: UUID?
    /// The row it comes from, and those that can follow.
    @State var row: Statement.Row?
    @State var waiting: [Statement.Row] = []
    /// What it started with. Something was typed when `current` is no longer the same.
    @State var original: EntryDraft
    @State var draft: EntryDraft
    @State var calculator: Calculator
    /// The amount as Copy or Quick add filled it in. Anything else was typed by the user.
    @State var filledIn: Calculator?
    @State var picksFromBefore = false
    @State var choseAccount: Bool
    /// The user chose to save without a category.
    @State var skipsCategory: Bool
    @State var openedCategory: MoneyCategory?
    @State var active: Row?
    @State var picker: Picker?
    @State var extra: Extra?
    @State var usesCamera = false
    @State var choosesPhotos = false
    @State var chosenPhotos: [PhotosPickerItem] = []
    /// Photos that are still being made ready.
    @State var photosToCome = 0
    @State var newCategory: MoneyCategory?
    @State var newCategoryID: UUID?
    @State var notes = NoteIndex(uses: [])
    @State var problem: String?
    /// Of what scrolls.
    @State var height: CGFloat = 0
    @FocusState var editsNote: Bool
    /// Which of the entry screens shows, while the user decides.
    @AppStorage("entryStyle") var style = EntryStyle.current
    /// Step by step: a line of the summary is being changed, so going back leads there.
    @State var isFixing = false

    init(_ draft: EntryDraft, isNew: Bool) {
        self.isNew = isNew
        _original = State(initialValue: draft)
        _draft = State(initialValue: draft)
        // A new entry that has an amount already is a copy.
        let isCopy = isNew && draft.amount > .zero, calculator = Calculator(draft.amount, isReplacedByTyping: isCopy)
        _calculator = State(initialValue: calculator)
        _filledIn = State(initialValue: isCopy ? calculator : nil)
        _choseAccount = State(initialValue: !isNew || isCopy)
        _skipsCategory = State(initialValue: (!isNew || isCopy) && draft.categoryID == nil)
        // One that is there already shows as a whole first.
        _active = State(initialValue: isNew ? .amount : nil)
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
        _active = State(initialValue: nil)
    }

    var current: EntryDraft {
        var current = draft
        current.amount = calculator.value ?? .zero
        return current
    }
    var entry: LedgerEntry? { try? store.entry(from: current) }
    var isOnEMI: Bool { draft.emi != nil }
    /// Something on EMI, transfers and what repeats are always in rupees.
    var takesCurrency: Bool {
        rule == nil && draft.kind != .transfer && !isOnEMI && (isNew || store.ledger.entries.first { $0.id == draft.id }?.isInstalment != true)
    }
    var isOnCard: Bool { store.ledger.account(draft.accountID)?.group == .creditCard }
    var category: MoneyCategory? { draft.categoryID.flatMap { store.categories[$0] } }

    var title: String { rule != nil ? "Edit repeat" : "\(isNew ? "New" : "Edit") \(isOnEMI ? "EMI purchase" : "entry")" }

    var body: some View {
        VStack(spacing: 0) {
            switch style {
            case .current: linesLayout
            case .simple: simpleLayout
            case .steps: stepsLayout
            }
        }
        .animation(.snappy(duration: 0.25), value: active)
        .floatingSheet(isPresented: Binding { picker != nil } set: { if !$0 { picker = nil } }) { pickerContent }
        .onChange(of: active) { if active == .category { openedCategory = nil } }
        .onChange(of: editsNote) {
            // After the note comes whatever is still missing, unless another line was tapped.
            if editsNote { active = .note } else if active == .note { active = nextRow }
        }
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
                    RepeatForm(buttonTitle: "Done", after: rule == nil ? max(draft.day, store.today) : store.today, next: next, left: left,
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
        .onChange(of: store.today) { yesterday, today in
            // A new entry for today that was left open. Once something is typed, its day stays.
            guard isNew, row == nil, current == original, draft.day == yesterday else { return }
            (original.day, draft.day) = (today, today)
        }
        .onChange(of: draft.day) {
            resetTicks()
            if rule == nil, let next = draft.repeats?.next, next <= draft.day { draft.repeats?.next = nil }
        }
        .onChange(of: draft.accountID) { resetTicks() }
        .onChange(of: draft.toAccountID) { resetTicks() }
    }

    // MARK: The current layout

    var linesLayout: some View {
        VStack(spacing: 0) {
            SheetHeader(title: title, extra: isNew && !isOnEMI && row == nil ? ("star", "Quick add", { editsNote = false; picksFromBefore = true }) : nil)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 0) {
                        if rule == nil {
                            KindTabs(kinds: [.income, .expense, .transfer, .refund].filter { row?.kinds.contains($0) ?? true },
                                     selection: Binding { draft.kind } set: { change(to: $0) }).padding(.bottom, 8)
                        }
                        if let row, !row.text.isEmpty {
                            Text(row.text).textStyle(.label).foregroundStyle(Color.textPrimary).lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                                .accessibilityLabel("On the statement: \(row.text)")
                        }
                        rows
                        // Tall enough to let the note move to the top, so there is room for them above the keyboard.
                        if editsNote { suggestions.frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading) } else { more }
                    }
                    .padding(.horizontal, Metrics.margin)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                    .id(Edge.top)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                .task(id: Room(row: active, height: height)) {
                    // Starts again until the keypad, choices or keyboard have come up.
                    guard let active, (try? await Task.sleep(for: .milliseconds(150))) != nil else { return }
                    withAnimation {
                        // The amount is near the top, so the whole beginning fits.
                        if active == .amount, !typeSize.isAccessibilitySize { reader.scrollTo(Edge.top, anchor: .top) }
                        else { reader.scrollTo(active, anchor: active == .note ? .top : nil) }
                    }
                }
            }
            if !editsNote { bottom }
        }
    }

    /// Money spent on a loan, which it pays off as well.
    var paysLoan: Bool { draft.kind == .expense && draft.emi == nil && store.ledger.account(draft.toAccountID)?.group == .loan }
    var hasTo: Bool { draft.kind == .transfer || paysLoan }

    // MARK: Amount

    /// The result of a sum, and what was paid in another currency.
    var amountDetail: String? {
        guard calculator.value != nil else { return "Can't divide by zero" }
        let sum = calculator.hasOperator ? "= \(current.amount.formatted())" : nil
        let paid = takesCurrency && current.amount > .zero ? draft.original?.text(for: current.amount) : nil
        let lines = [sum, paid].compactMap(\.self)
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// The day of the next one if it repeats like this.
    func next(_ terms: RepeatTerms) -> Day {
        rule.map { $0.changed(to: $0.entry, terms, today: store.today).next } ?? terms.first(after: draft.day, today: store.today)
    }

    /// How many it adds if it repeats like this, or nil without an end.
    func left(_ terms: RepeatTerms) -> Int? {
        if let rule { return rule.changed(to: rule.entry, terms, today: store.today).left }
        return terms.left(after: draft.day, today: store.today)
    }

    var repeatDetail: String? {
        draft.repeats.map { terms in "Next one: \(next(terms).title(today: store.today))\(terms.last.map { ", last one: \($0.title(today: store.today))" } ?? "")" }
    }

    /// What the entry does to the account on this side, or what that has now.
    func accountDetail(_ side: LedgerEntry.Side) -> String? {
        guard rule == nil, let account = store.ledger.account(side == .from ? draft.accountID : draft.toAccountID), let text = figure(side, of: account) else { return nil }
        // Its name is on the line already. A shared limit has another one, which stays.
        guard text.hasPrefix("\(account.name) ") else {
            guard side == .to, draft.kind == .transfer, store.ledger.loan(account.id) != nil else { return text }
            return "\(text)\nA transfer isn't spending. Choose Expense for an EMI."
        }
        let rest = text.dropFirst(account.name.count + 1)
        return rest.prefix(1).uppercased() + rest.dropFirst()
    }

    func figure(_ side: LedgerEntry.Side, of account: Account) -> String? {
        if side == .from, let terms = draft.emi, terms.count > 0, current.amount > .zero {
            do { return store.outcomeText(of: try store.plan(from: current)) } catch { return error.localizedDescription }
        }
        return entry.map { store.outcomeText(of: $0, side) } ?? store.figureText(for: account)
    }

    func change(to kind: EntryKind) {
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
        // An expense only goes to a loan, which it pays off.
        if draft.toAccountID == draft.accountID || kind == .expense && store.ledger.loan(draft.toAccountID) == nil { draft.toAccountID = nil }
        // The line that was open may be gone.
        if kind == .transfer ? active == .category : active == .to && !paysLoan { active = nextRow }
    }

    /// Everything but the day, and an amount or repeat the user chose already.
    func fill(from entry: EntryTemplate) {
        let hasTyped = !calculator.isEmpty && calculator != filledIn
        var next = store.ledger.draft(entry, on: draft.day, categories: store.categories)
        next.repeats = next.kind == .refund ? nil : draft.repeats
        if hasTyped { next.original = draft.original }
        next.photoIDs = draft.photoIDs
        (draft, choseAccount, skipsCategory) = (next, true, entry.categoryID == nil)
        guard !hasTyped else { return active = nextRow }
        active = .amount
        calculator = Calculator(entry.amount, isReplacedByTyping: true)
        filledIn = calculator
    }

    /// An answer belongs to one account and day. Going back to the saved ones brings the saved answer back.
    func resetTicks() {
        let isSameDay = draft.day == original.day
        draft.isInFromFigure = isSameDay && draft.accountID == original.accountID && original.isInFromFigure
        draft.isInToFigure = isSameDay && draft.toAccountID == original.toAccountID && original.isInToFigure
    }

    // MARK: Lines

    @ViewBuilder var rows: some View {
        dateRow
        FormLine(label: isOnEMI ? "Full price" : "Amount", spoken: calculator.isEmpty ? "not entered" : current.amount.formatted(), isActive: active == .amount,
                 detail: amountDetail, isProblem: calculator.value == nil, action: { open(.amount) }) {
            TypedAmount(calculator: calculator, isActive: active == .amount)
        } extra: {
            if draft.kind == .transfer {
                LineButton(symbol: "percent", title: draft.fee > .zero ? "Fee \(draft.fee.formatted())" : "Fee", isChosen: draft.fee > .zero) { extra = .fee }
            } else if takesCurrency {
                LineButton(symbol: "dollarsign.circle", title: draft.original?.formatted() ?? "Currency", isChosen: draft.original != nil) { extra = .currency }
                    .accessibilityLabel(draft.original.map { "\(draft.kind == .expense ? "Paid" : "Received") in another currency, \($0.formatted())" } ?? "Another currency")
            }
        }
        .id(Row.amount)
        if draft.kind != .transfer {
            FormLine(label: "Category", spoken: category.map { store.categories.fullName(of: $0) } ?? (skipsCategory ? "No category" : "not chosen"),
                     isActive: active == .category, action: { open(.category) }) {
                LineValue(text: category.map { "\(store.categories.emoji(for: $0) ?? "") \(store.categories.fullName(of: $0))".trimmingCharacters(in: .whitespaces) }
                               ?? (skipsCategory ? "No category" : nil), hint: "Choose")
            }
            .id(Row.category)
        }
        accountRow(draft.kind == .transfer ? "From" : isOnEMI ? "Card" : "Account", .from, draft.accountID)
        if hasTo { accountRow(paysLoan ? "Pays off" : "To", .to, draft.toAccountID) }
        noteRow
    }

    @ViewBuilder var dateRow: some View {
        if rule != nil {
            FormLine(label: "Repeats", spoken: draft.repeats?.frequency.title ?? "", detail: repeatDetail.map { "\($0)\nEarlier ones stay as they are" }, action: { extra = .repeats }) {
                LineValue(text: draft.repeats?.frequency.title, hint: "Choose")
            }
        } else {
            let day = draft.day.days(until: store.today), isNear = day == 0 || day == 1, name = draft.day.title(today: store.today)
            let title = isNear ? "\(name), \(draft.day.nearTitle)" : name
            FormLine(label: "Date", spoken: title, detail: repeatDetail, action: { editsNote = false; picker = .day }) {
                LineValue(text: title, hint: "", shorter: isNear ? "\(name), \(draft.day.shortDate)" : nil)
            } extra: {
                if isNew, draft.kind != .refund, !isOnEMI {
                    LineButton(symbol: "repeat", title: draft.repeats?.frequency.title ?? "Repeat", isChosen: draft.repeats != nil) { extra = .repeats }
                        .accessibilityLabel(draft.repeats.map { "Repeats, \($0.frequency.title)" } ?? "Repeat")
                }
            }
        }
    }

    func accountRow(_ label: String, _ side: LedgerEntry.Side, _ id: UUID?) -> some View {
        let row = side == .from ? Row.from : .to, name = store.ledger.account(id)?.name, months = draft.emi?.count ?? 0
        return FormLine(label: label, spoken: name ?? "not chosen", isActive: active == row, detail: accountDetail(side), action: { open(row) }) {
            LineValue(text: name, hint: "Choose")
        } extra: {
            if row == .to, paysLoan {
                Button { draft.toAccountID = nil; if active == .to { active = nextRow } } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textLargeMuted).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Not for the loan")
            } else if draft.kind == .expense, !paysLoan, isOnCard || isOnEMI, draft.repeats == nil {
                LineButton(symbol: "calendar.badge.clock", title: months > 0 ? "\(months) months" : isOnEMI ? "Months" : "EMI", isChosen: months > 0) { extra = .emi }
                    .accessibilityLabel(months > 0 ? "EMI, \(months) months" : "EMI")
            }
        }
        .id(row)
    }

    var noteRow: some View {
        FormLine(label: "Note", isActive: editsNote, isLast: true) {
            TextField("Note", text: $draft.note, prompt: Text("What was it for?").foregroundStyle(Color.textLargeMuted))
                .fontWeight(.medium)
                .foregroundStyle(Color.textPrimary)
                .focused($editsNote)
                .submitLabel(.done)
                .autocorrectionDisabled()
        } extra: {
            if !draft.note.isEmpty {
                Button { draft.note = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textLargeMuted).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear note")
            }
        }
        // The field itself is only as high as its text.
        .onTapGesture { editsNote = true }
        .id(Row.note)
    }

    /// What most entries don't need.
    @ViewBuilder var more: some View {
        Rectangle().fill(Color.track).frame(height: 8).padding(.horizontal, -Metrics.margin).padding(.vertical, 12)
        FormLine(label: "Description", spoken: draft.details, isLast: true, action: { extra = .details }) {
            LineValue(text: draft.details.isEmpty ? nil : draft.details, hint: "Anything more")
        } extra: {
            if rule == nil {
                LineButton(symbol: "camera", title: photosToCome > 0 ? "Adding…" : draft.photoIDs.isEmpty ? "Photo" : counted(draft.photoIDs.count, "photo", "photos"),
                          isChosen: !draft.photoIDs.isEmpty) { picker = .photos }
                    .disabled(photosToCome > 0)
            }
        }
        if rule == nil {
            AlreadyInCard(kind: draft.kind, day: draft.day, fromID: draft.accountID, toID: hasTo ? draft.toAccountID : nil,
                          isInFrom: $draft.isInFromFigure, isInTo: $draft.isInToFigure).padding(.top, 14)
        }
    }

    var asksIfIncluded: Bool {
        rule == nil && [draft.accountID, hasTo ? draft.toAccountID : nil].compactMap(\.self).contains { store.asksIfIncluded(accountID: $0, day: draft.day) }
    }

    func open(_ row: Row) {
        editsNote = false
        active = row
    }

    /// The next line that needs something, or nil when all have it.
    var nextRow: Row? {
        if current.amount <= .zero { return .amount }
        if draft.kind != .transfer, draft.categoryID == nil, !skipsCategory { return .category }
        if draft.accountID == nil { return .from }
        return draft.kind == .transfer && draft.toAccountID == nil ? .to : nil
    }

    // MARK: Keypad and choices

    /// Belongs to the line that is being filled in. Without one there are only the buttons to save.
    var bottom: some View {
        // Not higher than this, so the lines down to the note stay in view above it. Large text makes the form scroll anyway.
        AtMost(height: typeSize.isAccessibilitySize ? .infinity : 328) {
            VStack(spacing: 0) { bottomContent }
        }
        .background(Color.card.ignoresSafeArea())
        .overlay(alignment: .top) { Rectangle().fill(Color.cardBorder).frame(height: 1) }
    }

    @ViewBuilder var bottomContent: some View {
        switch active {
        case .category:
            choices {
                CategoryPicker(kind: draft.kind.categoryKind ?? .expense, selected: draft.categoryID, opened: $openedCategory, shrinks: true) { id in
                    (draft.categoryID, skipsCategory) = (id, id == nil)
                    active = nextRow
                } onCreate: { category in
                    active = nil
                    (newCategoryID, newCategory) = (category.id, category)
                }
            }
        case .from:
            choices {
                AccountPicker(title: draft.kind == .transfer ? "From" : isOnEMI ? "Card" : "Account", selected: draft.accountID, excluded: nil, onlyCards: isOnEMI, shrinks: true) { id in
                    (draft.accountID, choseAccount) = (id, true)
                    if draft.toAccountID == id { draft.toAccountID = nil }
                    active = nextRow
                }
            }
        case .to:
            choices {
                AccountPicker(title: paysLoan ? "Pays off" : "To", selected: draft.toAccountID, excluded: draft.accountID, only: paysLoan ? Set(store.loanAccounts.map(\.id)) : nil, shrinks: true) { draft.toAccountID = $0; active = nextRow }
            }
        case .amount:
            Keypad(calculator: $calculator, onHide: { active = nil }).padding(.horizontal, 14).padding(.top, 10)
            saveButtons
        case .note, nil:
            saveButtons
        }
    }

    func choices(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .overlay(alignment: .topTrailing) {
                Button { active = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.textSecondary).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close the choices")
                .padding(.trailing, 14)
                .padding(.top, 2)
            }
    }

    @ViewBuilder var pickerContent: some View {
        switch picker {
        case .day: DayPicker(day: draft.day) { draft.day = $0; picker = nil }
        case .photos:
            PhotoChoices(photoIDs: draft.photoIDs, onCamera: openCamera, onLibrary: { (picker, choosesPhotos) = (nil, true) }) { id in
                draft.photoIDs.removeAll { $0 == id }
            }
        case .more: moreChoices
        case nil: EmptyView()
        }
    }

    /// A category made from here is chosen right away.
    func pickNewCategory() {
        guard let id = newCategoryID else { return }
        newCategoryID = nil
        if store.categories[id]?.kind == draft.kind.categoryKind {
            draft.categoryID = id
            active = nextRow
        } else {
            active = .category
        }
    }

    // MARK: Photos

    func openCamera() {
        picker = nil
        if Camera.isAllowed { usesCamera = true } else { router.say("Allow the camera in the Settings app, under MyMoney", isProblem: true) }
    }

    func addChosenPhotos() {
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

    func add(_ files: [Data], of count: Int = 1) async {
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

    /// Fills the note only, never the category, account or amount.
    var suggestions: some View {
        let found = notes.suggestions(for: draft.note)
        return VStack(alignment: .leading, spacing: 4) {
            if !found.isEmpty {
                Text("From your notes").textStyle(.label).foregroundStyle(Color.textSecondary)
                NoteSuggestionList(suggestions: found) { draft.note = $0; editsNote = false }
            }
        }
        .padding(.top, 14)
    }

    // MARK: Saving

    /// The next thing to fill in, or nil when the entry can be saved.
    var missing: (title: String, fix: (() -> Void)?)? {
        if photosToCome > 0 { return ("Adding the photo…", nil) }
        if current.amount <= .zero { return (isOnEMI ? "Enter the full price" : "Enter an amount", active == .amount ? nil : { open(.amount) }) }
        switch nextRow {
        case .category: return ("Choose a category", { open(.category) })
        case .from: return (isOnEMI ? "Choose a card" : "Choose an account", { open(.from) })
        case .to: return ("Choose where it goes", { open(.to) })
        default: break
        }
        if draft.emi?.count == 0 { return ("Choose the months", { extra = .emi }) }
        // The keypad covers a question that decides the balance.
        return active == .amount && asksIfIncluded ? ("Next", { active = nil }) : nil
    }

    @ViewBuilder var saveButtons: some View {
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
    var another: (title: String, action: () throws -> Void)? {
        guard isNew else { return nil }
        guard row != nil else { return ("Save, add more", { try save(); startAgain() }) }
        return waiting.isEmpty ? nil : ("Save, next", { try save(); goOn() })
    }

    func save() throws {
        if let rule {
            let undo = store.undo(ofRepeat: rule.id)
            try store.save(store.repeatRule(from: current))
            return router.say("Changed") { [store, router] in router.attempt { try store.send(undo) } }
        }
        let undo = store.undo(of: draft.id)
        if isOnEMI { try store.save(store.plan(from: current)) } else { try store.save(store.entry(from: current), repeating: draft.repeats) }
        router.say(isNew ? "\(current.amount.formatted()) saved" : "Changed") { [store, router] in router.attempt { try store.send(undo) } }
    }

    func goOn() {
        guard let statementID, !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        let nextDraft = store.ledger.draft(next, as: store.ledger.kind(of: next, accountID: statementID), accountID: statementID)
        (row, draft, calculator, filledIn, skipsCategory, active) = (next, nextDraft, Calculator(nextDraft.amount), nil, false, nil)
    }

    /// The same kind, account and day, because several spends are often added in one go.
    func startAgain() {
        var next = EntryDraft(kind: draft.kind, day: draft.day)
        (next.accountID, next.toAccountID, next.emi) = (draft.accountID, draft.toAccountID, isOnEMI ? EMITerms() : nil)
        (original, draft, calculator, filledIn, skipsCategory, active, isFixing) = (next, next, Calculator(), nil, false, .amount, false)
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
    let kind: EntryKind
    let day: Day
    let fromID: UUID?
    var toID: UUID?
    @Binding var isInFrom: Bool
    @Binding var isInTo: Bool

    var body: some View {
        let sides = [(LedgerEntry.Side.from, $isInFrom), (.to, $isInTo)].compactMap { side, isIn in
            question(side, isIn: isIn.wrappedValue).map { (text: $0, isIn: isIn) }
        }
        if !sides.isEmpty {
            VStack(spacing: 8) {
                ForEach(sides, id: \.text.title) { side in
                    CheckRow(title: side.text.title, detail: side.text.detail, isOn: side.isIn.wrappedValue) { side.isIn.wrappedValue.toggle() }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .card(padding: 0)
        }
    }

    /// The title says when to tick it, the detail what happens to the figure.
    private func question(_ side: LedgerEntry.Side, isIn: Bool) -> (title: String, detail: String)? {
        guard let account = store.ledger.account(side == .from ? fromID : toID), store.asksIfIncluded(accountID: account.id, day: day),
              let checkpoint = store.ledger.decidingCheckpoint(for: account.id) else { return nil }
        let when = switch day.days(until: store.today) {
        case 0: "today"
        case 1: "yesterday"
        default: "on \(day.title(today: store.today))"
        }
        let figure = account.group == .creditCard ? "limit left" : "balance"
        let title = switch kind {
        case .expense where side == .to: "I paid this before I set what I owe on \(account.name)"
        case .expense: "I paid this before I set the \(figure)"
        case .income, .refund: "I got this before I set the \(figure)"
        // Both accounts can ask. The name comes last, because a long one is cut off.
        case .transfer:
            "\(side == .from ? "I sent this" : "It arrived") before I set the \(figure) \(account.group == .creditCard ? "on" : "of") \(store.title(for: checkpoint.target))"
        }
        // What is owed on a loan goes the other way.
        let amount = (account.group.isDebt ? -checkpoint.amount : checkpoint.amount).formatted()
        let isLess = (side == .from && (kind == .expense || kind == .transfer)) != account.group.isDebt
        return (title, isIn ? "The \(amount) you set \(when) stays the same" : "It \(isLess ? "comes off" : "adds to") the \(amount) you set \(when)")
    }
}
