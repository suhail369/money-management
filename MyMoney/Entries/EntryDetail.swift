import MoneyCore
import MoneyStorage
import SwiftUI

/// Everything about one entry, with Edit and Delete.
struct EntryDetail: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    let entry: LedgerEntry

    var body: some View {
        let category = entry.categoryID.flatMap { store.categories[$0] }
        VStack(alignment: .leading, spacing: 14) {
            Text(entry.note.isEmpty ? category?.name ?? entry.kind.title : entry.note)
                .textStyle(.title).foregroundStyle(Color.textPrimary).padding(.trailing, 40).accessibilityAddTraits(.isHeader)
            AmountText(amount: entry.amount)
            VStack(spacing: 8) {
                line("Kind", entry.kind.title)
                if entry.kind != .transfer { line("Category", category.map { "\(store.categories.icon(for: $0)) \(store.categories.fullName(of: $0))" } ?? "None") }
                line(entry.kind == .transfer ? "Accounts" : "Account", store.accountNames(of: entry))
                line("Date", entry.day.title(today: store.today))
                if entry.fee > .zero { line("Fee", entry.fee.formatted()) }
            }
            if !entry.details.isEmpty { Text(entry.details).textStyle(.body).foregroundStyle(Color.textPrimary) }
            HStack(spacing: 10) {
                Button("Delete", action: delete).buttonStyle(.pill(.blocked))
                Button("Edit") {
                    router.opened = nil
                    router.sheet = .entry(store.ledger.draft(editing: entry), isNew: false)
                }
                .buttonStyle(.pill())
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(Color.textSecondary)
            Spacer(minLength: 16)
            Text(value).foregroundStyle(Color.textPrimary).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
        }
        .textStyle(.body)
        .accessibilityElement(children: .combine)
    }

    private func delete() {
        router.opened = nil
        router.attempt {
            try store.delete(entryID: entry.id)
            router.say("Deleted") { [store] in try? store.save(entry) }
        }
    }
}
