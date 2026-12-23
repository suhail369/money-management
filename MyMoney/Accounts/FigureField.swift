import MoneyCore
import MoneyStorage
import SwiftUI

/// The balance or limit inside a form that edits something else. Updating it opens on top, so nothing typed in the form is lost.
struct FigureField: View {
    @Environment(MoneyStore.self) private var store
    let target: Checkpoint.Target
    @State private var isUpdating = false

    var body: some View {
        let figure = store.ledger.figure(for: target, on: store.today)
        Button { isUpdating = true } label: {
            FormField(label: label, hint: store.confirmedLabel(target)) {
                HStack(spacing: 12) {
                    Text(figure.map { (isDebt ? -$0 : $0).formatted() } ?? "Not set yet")
                        .foregroundStyle(figure == nil ? Color.textSecondary : .textPrimary)
                    Spacer(minLength: 0)
                    Text(figure == nil ? "Set" : "Update").textStyle(.row).foregroundStyle(Color.accentText)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $isUpdating) { ConfirmView(target: target, canEdit: false).appSheet() }
    }

    private var account: Account? {
        if case .account(let id) = target { store.ledger.account(id) } else { nil }
    }
    private var isDebt: Bool { account?.group.isDebt ?? false }
    private var label: String {
        guard let account, account.group != .creditCard else { return "Limit left" }
        return isDebt ? "You owe" : "Balance"
    }
}
