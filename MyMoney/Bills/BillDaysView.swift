import MoneyCore
import MoneyStorage
import SwiftUI

/// Every card with its statement and due day, to fill in one after the other.
struct BillDaysView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Copy both days from each card's latest statement. Only the day of the month matters.").textStyle(.body).foregroundStyle(Color.textSecondary)
                if !store.cardsInUse.isEmpty {
                    RowCard(items: store.cardsInUse) { card in
                        BillRow(title: card.name, detail: card.billDays?.title ?? "Not set yet", color: card.billDays == nil ? .accentText : .textSecondary) {
                            router.sheet = .billDays(cardID: card.id)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Statement and due days")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Two taps for one card: the day its statement comes, and the day it is due.
struct BillDaysForm: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let cardID: UUID
    @State private var statement: Int?
    @State private var due: Int?

    init(card: Account?) {
        cardID = card?.id ?? UUID()
        _statement = State(initialValue: card?.billDays?.statement)
        _due = State(initialValue: card?.billDays?.due)
    }

    var body: some View {
        FormSheet(title: store.ledger.account(cardID)?.name ?? "Card", buttonTitle: "Save", edited: [statement, due], save: save) {
            DayOfMonthGrid(title: "Statement day", selection: $statement)
            DayOfMonthGrid(title: "Due day", selection: $due)
            if let example { Text(example).textStyle(.label).foregroundStyle(Color.textSecondary) }
            if store.ledger.account(cardID)?.billDays != nil {
                Button("Remove both days") {
                    router.attempt { try store.removeBillDays(cardID: cardID) }
                    dismiss()
                }
                .buttonStyle(.pill(.blocked))
            }
        }
    }

    /// Shows what the two days mean, so a mix-up is seen before saving.
    private var example: String? {
        guard let statement, let due else { return nil }
        let days = BillDays(statement: statement, due: due, since: store.today), month = store.today.inMonth
        return "The statement of \(days.statementDay(in: month).shortDate) is due on \(days.dueDay(in: month).shortDate)." + (max(statement, due) > 28 ? " A shorter month uses its last day." : "")
    }

    private func save() throws {
        guard let statement, let due else { throw StoreError.billDaysMissing }
        try store.setBillDays(statement: statement, due: due, cardID: cardID)
        router.say("Saved")
    }
}

/// The numbers 1 to 31, as on a calendar.
private struct DayOfMonthGrid: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    @Binding var selection: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).textStyle(.row).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: typeSize.isAccessibilitySize ? 5 : 7), spacing: 0) {
                ForEach(1...31, id: \.self) { day in
                    let isSelected = selection == day
                    Button { selection = day } label: {
                        Text("\(day)").textStyle(.body).fontWeight(isSelected ? .semibold : .regular)
                            .foregroundStyle(isSelected ? Color.onAccent : .textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background { if isSelected { Circle().fill(Color.accent).padding(2) } }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title), \(day.ordinal)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .card(padding: 6)
            .sensoryFeedback(.selection, trigger: selection)
        }
    }
}
