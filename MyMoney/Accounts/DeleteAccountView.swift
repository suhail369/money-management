import MoneyCore
import MoneyStorage
import SwiftUI

/// Deletes an account or card. One that was used asks what happens to its entries.
struct DeleteAccountView: View {
    private enum Choice: Hashable { case hide, move, delete }

    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router

    let account: Account
    @State private var choice: Choice?
    /// Where the entries go.
    @State private var placeID: UUID?
    @State private var asksAgain = false
    @State private var problem: String?

    private var isCard: Bool { account.group == .creditCard }
    private var kind: String { isCard ? "card" : "account" }

    var body: some View {
        let contents = store.ledger.contents(of: account.id), places = store.ledger.placesToMove(from: account.id)
        VStack(spacing: 0) {
            SheetHeader(title: "Delete \(kind)")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(summary(contents)).textStyle(.body).foregroundStyle(Color.textSecondary)
                    if !contents.isEmpty { choices(places) }
                    if let note = loanNote(contents), contents.isEmpty || choice == .delete || choice == .move {
                        Text(note).textStyle(.label).foregroundStyle(Color.textSecondary).padding(.horizontal, contents.isEmpty ? 0 : 14)
                    }
                    if choice == .move {
                        MenuRow(title: "Move to", options: [nil] + places.map(\.id), selection: $placeID) { id in
                            id.flatMap { store.ledger.account($0) }.map { $0.owner == .family ? "\($0.name), family" : $0.name } ?? "Choose"
                        }
                        .card(padding: 14)
                    }
                    changes
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            SaveButton(title: buttonTitle(contents), isEnabled: contents.isEmpty || choice == .hide || removal != nil, isDanger: choice != .hide, problem: $problem) {
                if choice == .hide { try hide() } else if choice == .delete { asksAgain = true } else { try delete(removal) }
            }
        }
        .onChange(of: choice) { problem = nil }
        .confirmationDialog("Delete \(account.name) and everything on it?", isPresented: $asksAgain, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                do { try delete(.withEntries) } catch { problem = error.localizedDescription }
            }
        } message: {
            Text("\(amounts(contents)) will be gone, also from past months. You can undo it only right away.")
        }
    }

    /// Nil while something is still to be chosen.
    private var removal: AccountRemoval? {
        switch choice {
        case .move: placeID.map { .movingEntries(to: $0) }
        case .delete: .withEntries
        case .hide, nil: nil
        }
    }

    private func summary(_ contents: AccountContents) -> String {
        guard !contents.isEmpty else {
            return contents.loanPayments + contents.loanRepeats == 0 ? "\(account.name) has no entries." : "\(account.name) goes, with its rate, EMI and amount owed."
        }
        let days = contents.days.map { $0.lowerBound == $0.upperBound ? ", on \(full($0.lowerBound))" : ", from \(full($0.lowerBound)) to \(full($0.upperBound))" } ?? ""
        return "\(account.name) has \(amounts(contents))\(days). What should happen to them?"
    }

    /// What happens to the payments of a loan, whatever the user chooses for the rest.
    private func loanNote(_ contents: AccountContents) -> String? {
        let parts = [contents.loanPayments > 0 ? "What you paid off stays in your history as spending." : nil, contents.loanRepeats > 0 ? "Its repeating payments stop." : nil].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private func amounts(_ contents: AccountContents) -> String {
        [contents.entries > 0 ? counted(contents.entries, "entry", "entries") : nil, contents.plans > 0 ? counted(contents.plans, "EMI", "EMIs") : nil,
         contents.repeats > 0 ? counted(contents.repeats, "repeating entry", "repeating entries") : nil].compactMap(\.self).formatted(.list(type: .and))
    }

    private func full(_ day: Day) -> String { day.date().formatted(.dateTime.day().month(.abbreviated).year()) }

    private func choices(_ places: [Account]) -> some View {
        VStack(spacing: 0) {
            CheckRow(title: "Keep them under this name", detail: "Hides the \(kind). You can show it again.", isOn: choice == .hide) { choice = .hide }
            DashedLine()
            if !places.isEmpty {
                CheckRow(title: "Move them to another \(kind)", detail: "They stay in your history and spending.", isOn: choice == .move) { choice = .move }
                DashedLine()
            }
            CheckRow(title: "Delete them too", detail: "They leave your history and past spending.", isOn: choice == .delete) { choice = .delete }
        }
        .card(padding: 14)
    }

    /// Balances of other accounts that won't be the same afterwards.
    @ViewBuilder private var changes: some View {
        if let removal {
            let changed = store.ledger.figuresChanged(in: store.ledger.removing(account.id, removal), on: store.today)
            if !changed.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(changed, id: \.target) { change in
                        Text("\(store.title(for: change.target)) goes from \(change.before.formatted()) to \(change.after.formatted()).")
                    }
                    Text("Update it afterwards if your bank shows something else.")
                }
                .textStyle(.label).foregroundStyle(Color.warning).padding(.horizontal, 14)
            }
        }
    }

    private func buttonTitle(_ contents: AccountContents) -> String {
        guard !contents.isEmpty else { return "Delete \(kind)" }
        return switch choice {
        case nil: "Choose what happens"
        case .hide: "Hide \(kind)"
        case .move: placeID == nil ? "Choose where they go" : "Move and delete \(kind)"
        case .delete: "Delete \(kind) and entries"
        }
    }

    private func hide() throws {
        try store.setHidden(true, accountID: account.id)
        close()
        router.say("\(account.name) hidden") { [store, router, id = account.id] in router.attempt { try store.setHidden(false, accountID: id) } }
    }

    private func delete(_ removal: AccountRemoval?) throws {
        let undo = try store.delete(accountID: account.id, removal)
        close()
        // Also takes away an older Undo, which may need this account.
        router.say("\(account.name) deleted") { [store, router] in router.attempt { try store.send(undo) } }
    }

    /// Closes every sheet, and the pages of this account.
    private func close() {
        router.path.removeAll { page in
            switch page {
            case .account(let id), .bill(let id), .loanCalculator(let id), .loanYears(let id), .loanHistory(let id): id == account.id
            case .creditLine(let id): id == .account(account.id) || store.ledger.cards(in: id).isEmpty
            default: false
            }
        }
        router.sheet = nil
    }
}
