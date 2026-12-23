import MoneyCore
import MoneyStorage
import SwiftUI

/// Adds or edits a category or sub-category.
struct CategoryForm: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    let isNew: Bool
    /// Not when adding inside a category, because its kind is already known.
    private let asksKind: Bool
    @State private var draft: MoneyCategory
    /// Until the user touches the switch, it follows the name.
    @State private var choseStreak: Bool
    @State private var asksDelete = false
    @State private var problem: String?
    @FocusState private var editsName: Bool

    init(_ category: MoneyCategory, isNew: Bool) {
        self.isNew = isNew
        asksKind = isNew && category.parentID == nil
        _draft = State(initialValue: category)
        _choseStreak = State(initialValue: !isNew)
    }

    private var parent: MoneyCategory? { draft.parentID.flatMap { store.categories[$0] } }
    private var subcategories: [MoneyCategory] { store.categories.subcategories(of: draft.id) }
    private var parents: [MoneyCategory] { store.categories.main(draft.kind).filter { $0.id != draft.id } }

    var body: some View {
        FormSheet(title: title, buttonTitle: "Save", edited: [draft], save: save) {
            EmojiField(emoji: $draft.emoji, fallback: parent.flatMap { store.categories.emoji(for: $0) }, name: draft.name)
            FormField(label: "Name") {
                TextField("", text: $draft.name, prompt: Text(parent == nil ? "Such as Food" : "Such as Groceries").foregroundStyle(Color.textSecondary))
                    .focused($editsName)
                    .submitLabel(.done)
                    .accessibilityLabel("Name")
            }
            if asksKind {
                SegmentedPill(options: CategoryKind.allCases, selection: kind) { $0.title }
            }
            if subcategories.isEmpty, !parents.isEmpty { parentField }
            if draft.kind == .expense { streakSwitch }
            if !isNew { removal }
        }
        .onChange(of: draft.name) { suggestStreak() }
        .onChange(of: draft.parentID) { suggestStreak() }
        .onAppear {
            suggestStreak()
            editsName = isNew
        }
        .confirmationDialog("Delete \(draft.name)?", isPresented: $asksDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: delete)
        } message: {
            Text(subcategories.isEmpty ? "This can't be undone."
                 : "This also deletes \(subcategories.map(\.name).formatted(.list(type: .and))). It can't be undone.")
        }
    }

    private var title: String {
        let noun = draft.parentID == nil ? "category" : "sub-category"
        return isNew ? "Add \(noun)" : "Edit \(noun)"
    }

    /// Expense and income have their own main categories, so switching leaves the chosen one.
    private var kind: Binding<CategoryKind> {
        Binding { draft.kind } set: { draft.kind = $0; draft.parentID = nil }
    }

    private var parentField: some View {
        Menu {
            Picker("Inside", selection: $draft.parentID) {
                Text("None, main category").tag(UUID?.none)
                ForEach(parents) { Text($0.emojiAndName).tag(Optional($0.id)) }
            }
        } label: {
            FormField(label: "Inside") {
                HStack {
                    Text(parent?.emojiAndName ?? "None, main category")
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var streakSwitch: some View {
        Toggle(isOn: Binding { draft.breaksStreak } set: { draft.breaksStreak = $0; choseStreak = true }) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ends my no-spend streak").textStyle(.row).foregroundStyle(Color.textPrimary)
                Text("Turn off for needed spending, such as rent").textStyle(.label).foregroundStyle(Color.textSecondary)
            }
        }
        .tint(.accent)
        .card(padding: 14)
    }

    @ViewBuilder private var removal: some View {
        if store.canDelete(categoryID: draft.id) {
            Button("Delete \(draft.parentID == nil ? "category" : "sub-category")") { asksDelete = true }.buttonStyle(.pill(.blocked))
        } else {
            Text(store.repeats(categoryID: draft.id) ? "A repeating entry uses it, so it can't be deleted." : "Used by your entries, so it can't be deleted.").textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, 14)
        }
        if let problem { Text(problem).textStyle(.label).foregroundStyle(Color.danger) }
    }

    private func suggestStreak() {
        if !choseStreak { draft.breaksStreak = StreakDefault.breaksStreak(draft.name, inside: parent) }
    }

    private func save() throws {
        try store.save(draft)
        if draft.parentID != nil { closePage() }
        router.say(isNew ? "\(store.categories[draft.id]?.name ?? draft.name) added" : "Saved")
    }

    private func delete() {
        do {
            try store.delete(categoryID: draft.id)
            closePage()
            dismiss()
            router.say("\(draft.name) deleted")
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Only main categories have a page.
    private func closePage() { router.path = router.path.filter { $0 != .category(draft.id) } }
}

extension MoneyCategory {
    var emojiAndName: String { emoji.isEmpty ? name : "\(emoji) \(name)" }
}

extension CategoryKind {
    var title: String { self == .expense ? "Expense" : "Income" }
}
