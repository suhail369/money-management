import MoneyCore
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

/// A day that may not be known.
struct OptionalDateLine: View {
    let title: String
    @Binding var day: Day?
    /// Shown first when a day is added.
    let usual: Day
    let earliest: Day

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
                    Text("Not known").textStyle(.row).foregroundStyle(Color.accentText).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title): not known")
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
