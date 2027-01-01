import MoneyCore
import MoneyStorage
import SwiftUI

extension Frequency {
    /// More often than weekly is no subscription.
    static let ofSubscriptions: [Frequency] = [.weekly, .twoWeekly, .fourWeekly, .monthly, .monthEnd, .twoMonthly, .threeMonthly, .fourMonthly, .sixMonthly, .yearly]
}

/// Lines of a form in one card.
struct FormBox<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View { VStack(spacing: 0) { content }.padding(.vertical, 4).padding(.horizontal, 14).card(padding: 0) }
}

/// A day in such a card. The picker goes below a title that is too long.
struct DateLine: View {
    let title: String
    @Binding var date: Date
    var range: ClosedRange<Date> = .distantPast ... .distantFuture

    var body: some View {
        FormLineLayout(title: title) { DatePicker(title, selection: $date, in: range, displayedComponents: .date).labelsHidden() }
    }
}

/// A day that may not be known, or not be there at all.
struct OptionalDateLine: View {
    let title: String
    @Binding var day: Day?
    /// Shown first when a day is added.
    let usual: Day
    let earliest: Day
    /// What it says without a day.
    var none = "Not known"

    var body: some View {
        FormLineLayout(title: title) {
            if let known = day {
                HStack(spacing: 4) {
                    DatePicker(title, selection: Binding { known.date() } set: { day = Day($0) }, in: min(earliest, known).date()..., displayedComponents: .date).labelsHidden()
                    Button { withAnimation(.snappy) { day = nil } } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(Color.textLargeMuted).frame(width: 32, height: 44, alignment: .trailing).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear \(title)")
                }
            } else {
                Button { withAnimation(.snappy) { day = max(usual, earliest) } } label: {
                    Text(none).textStyle(.row).foregroundStyle(Color.accentText).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title): \(none.lowercased())")
                .accessibilityHint("Chooses a day")
            }
        }
    }
}

struct FormLineLayout<Control: View>: View {
    let title: String
    @ViewBuilder let control: Control

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { heading; Spacer(minLength: 0); control }
            VStack(alignment: .leading, spacing: 2) { heading; control }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 48)
    }

    private var heading: some View { Text(title).textStyle(.row).foregroundStyle(Color.textPrimary) }
}

/// A line with something to choose, such as an account.
struct PickLine: View {
    let title: String
    let value: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
                Spacer(minLength: 8)
                Text(value).textStyle(.row).foregroundStyle(Color.accentText).multilineTextAlignment(.trailing)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.textLargeMuted).accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The account and category of a payment, on two lines. The form around them needs `payingChoices`.
struct PayingLines: View {
    enum Choice { case account, category }

    @Environment(MoneyStore.self) private var store
    let accountID: UUID?
    let categoryID: UUID?
    @Binding var choice: Choice?

    var body: some View {
        PickLine(title: "Paid from", value: store.ledger.account(accountID)?.name ?? "Choose") { choose(.account) }
        DashedLine()
        PickLine(title: "Category", value: category) { choose(.category) }
    }

    private var category: String {
        categoryID.flatMap { store.categories[$0] }.map { "\(store.categories.icon(for: $0)) \(store.categories.fullName(of: $0))" } ?? "None"
    }

    /// The keyboard goes first, or else it stays over half of the choices.
    private func choose(_ new: Choice) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        choice = new
    }
}

extension View {
    /// Shows the choices of `PayingLines` over the whole form.
    func payingChoices(_ choice: Binding<PayingLines.Choice?>, accountID: Binding<UUID?>, categoryID: Binding<UUID?>, excluding excluded: UUID? = nil) -> some View {
        modifier(PayingChoices(choice: choice, accountID: accountID, categoryID: categoryID, excluded: excluded))
    }
}

private struct PayingChoices: ViewModifier {
    @Environment(MoneyStore.self) private var store
    @Binding var choice: PayingLines.Choice?
    @Binding var accountID: UUID?
    @Binding var categoryID: UUID?
    let excluded: UUID?
    @State private var openedCategory: MoneyCategory?
    @State private var newCategory: MoneyCategory?
    @State private var newCategoryID: UUID?

    func body(content: Content) -> some View {
        content
            .floatingSheet(isPresented: Binding { choice != nil } set: { if !$0 { choice = nil } }) { choices }
            .sheet(item: $newCategory, onDismiss: pickNewCategory) { CategoryForm($0, isNew: true).appSheet() }
            .onChange(of: choice) { if choice != nil { openedCategory = nil } }
    }

    @ViewBuilder private var choices: some View {
        switch choice {
        case .account:
            AccountPicker(title: "Paid from", selected: accountID, excluded: excluded) { id in (accountID, choice) = (id, nil) }
        case .category:
            CategoryPicker(kind: .expense, selected: categoryID, opened: $openedCategory) { id in
                (categoryID, choice) = (id, nil)
            } onCreate: { category in
                choice = nil
                (newCategoryID, newCategory) = (category.id, category)
            }
        case nil: EmptyView()
        }
    }

    /// A category made from here is chosen right away.
    private func pickNewCategory() {
        guard let id = newCategoryID else { return }
        newCategoryID = nil
        if store.categories[id]?.kind == .expense { categoryID = id }
    }
}

/// What a sheet of subscriptions often has in its last columns.
struct SignUpFields: View {
    @Binding var email: String
    @Binding var notes: String

    var body: some View {
        FormField(label: "Sign-up email") {
            TextField("", text: $email, prompt: Text("The one you log in with").foregroundStyle(Color.textSecondary))
                .keyboardType(.emailAddress).textContentType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done)
                .accessibilityLabel("Sign-up email")
        }
        FormField(label: "Notes") {
            TextField("", text: $notes, prompt: Text("Such as student discount, or $5 a month").foregroundStyle(Color.textSecondary), axis: .vertical)
                .textStyle(.body).lineLimit(1...6).accessibilityLabel("Notes")
        }
    }
}
