import MoneyCore
import MoneyStorage
import SwiftUI
import UniformTypeIdentifiers

/// Brings in entries from Money Manager: choose its Excel file, check what is inside, then import.
struct ImportView: View {
    private struct Preview { var match: ImportMatch, changes: ImportChanges }

    @Environment(MoneyStore.self) private var store
    @Environment(Backups.self) private var backups
    @Environment(Router.self) private var router
    @State private var preview: Preview?
    @State private var problem: String?
    @State private var picksFile = false
    @State private var isReading = false
    @State private var isSaving = false
    @State private var asksRemove = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let preview { contents(preview) } else { start }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            if let preview {
                Button(buttonTitle(preview.changes)) { save(preview.changes) }
                    .buttonStyle(.pill()).disabled(isSaving)
                    .padding(.horizontal, Metrics.margin).padding(.vertical, 8)
                    .background(Color.appBackground)
            }
        }
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Import")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picksFile, allowedContentTypes: [.spreadsheet]) { result in
            switch result {
            case .success(let file): read(file)
            case .failure(let error): problem = error.localizedDescription
            }
        }
    }

    // MARK: Before a file is chosen

    @ViewBuilder private var start: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconTile(symbol: "square.and.arrow.down.fill", color: .iconBlue)
                Text("From Money Manager").textStyle(.row).foregroundStyle(Color.textPrimary)
            }
            Text("In Money Manager, use “Export data to Excel” and save the file in Files. Then choose it here. You see what's inside before anything changes.")
                .textStyle(.body).foregroundStyle(Color.textSecondary)
            if let problem { Text(problem).textStyle(.label).foregroundStyle(Color.danger) }
            Button(isReading ? "Reading the file…" : "Choose the Excel file") { picksFile = true }.buttonStyle(.pill()).disabled(isReading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        if store.ledger.accounts.contains(where: { !$0.isHidden && $0.group != .cash }) {
            TitledSection(title: "From your bank") {
                ChoiceRow(title: "Check a statement", detail: "Compares it with your entries and shows what's missing", symbol: "doc.text.magnifyingglass", color: .iconBlue) {
                    router.path.append(.statement())
                }
            }
        }
        if store.importedCount > 0 {
            TitledSection(title: "Already imported") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("You can keep using Money Manager and import again. Only what is new comes in, and entries you changed here stay that way.")
                        .textStyle(.body).foregroundStyle(Color.textSecondary)
                    ChoiceRow(title: "Remove imported entries", detail: counted(store.importedCount, "entry", "entries"), symbol: "trash.fill", color: .iconBlack) {
                        asksRemove = true
                    }
                    .confirmationDialog("Remove \(counted(store.importedCount, "imported entry", "imported entries"))?", isPresented: $asksRemove, titleVisibility: .visible) {
                        Button("Remove", role: .destructive, action: removeImported)
                    } message: {
                        Text("Accounts, categories, balances and everything you added here stay.")
                    }
                }
            }
        }
    }

    // MARK: What is inside

    @ViewBuilder private func contents(_ preview: Preview) -> some View {
        let changes = preview.changes, file = preview.match.file
        TitledSection(title: "In this file") {
            VStack(spacing: 8) {
                DetailLine(title: "Dates", value: "\(full(file.firstDay)) to \(full(file.lastDay))")
                DetailLine(title: "New entries", value: changes.added.formatted())
                if changes.unchanged > 0 { DetailLine(title: "Already here", value: changes.unchanged.formatted()) }
                if changes.gone > 0 { DetailLine(title: "No longer in Money Manager", value: "\(changes.gone.formatted()), will be removed") }
                if !changes.categories.isEmpty { DetailLine(title: "New categories", value: changes.categories.count.formatted()) }
                let running = changes.plans.filter { !$0.instalments(after: store.today).isEmpty }.count
                if running > 0 { DetailLine(title: "EMIs still running", value: running.formatted()) }
            }
            .card()
        }
        if file.corrections > 0 || !file.problems.isEmpty { leftOut(file) }
        if changes.added > 0 {
            TitledSection(title: "Accounts") {
                VStack(alignment: .leading, spacing: 12) {
                    Text(changes.accounts.isEmpty ? "Check that each one goes into the right account."
                         : "Check the type of each one, because a card can't become a bank account later. Family money stays out of your totals and budget.")
                        .textStyle(.body).foregroundStyle(Color.textSecondary)
                    ForEach(accounts) { OldAccountCard(account: $0) }
                }
            }
        }
    }

    /// Every change of an account decides again what the import does.
    private var accounts: Binding<[ImportMatch.OldAccount]> {
        Binding { preview?.match.accounts ?? [] } set: { accounts in
            guard var match = preview?.match else { return }
            match.accounts = accounts
            preview = Preview(match: match, changes: match.changes(to: store.ledger, categories: store.categories, today: store.today))
        }
    }

    private func leftOut(_ file: MoneyManagerFile) -> some View {
        TitledSection(title: "Left out") {
            VStack(alignment: .leading, spacing: 10) {
                if file.corrections > 0 {
                    Text("\(counted(file.corrections, "balance correction", "balance corrections")). They aren't income or spending. You enter your real balances after this.")
                }
                if !file.unusedAccounts.isEmpty { Text("\(file.unusedAccounts.formatted(.list(type: .and))), without any entries.") }
                ForEach(file.problems.prefix(5), id: \.self) { Text("Row \($0.row.formatted(.number.grouping(.never))): \($0.reason).").foregroundStyle(Color.warning) }
                if file.problems.count > 5 { Text("And \(counted(file.problems.count - 5, "more row", "more rows")) like these.").foregroundStyle(Color.warning) }
            }
            .textStyle(.body).foregroundStyle(Color.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    private func full(_ day: Day) -> String { day.date().formatted(.dateTime.day().month(.abbreviated).year()) }

    private func buttonTitle(_ changes: ImportChanges) -> String {
        if isSaving { return "Importing…" }
        if changes.isEmpty { return "Nothing new, done" }
        return changes.added > 0 ? "Import \(counted(changes.added, "entry", "entries"))" : "Update"
    }

    // MARK: Work

    /// Thousands of entries take a moment, so the file is read in the background.
    private func read(_ file: URL) {
        (isReading, problem) = (true, nil)
        let ledger = store.ledger, categories = store.categories, today = store.today
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result {
                    let match = ImportMatch(file: try MoneyManagerFile(data: PickedFile.contents(of: file)), ledger: ledger, categories: categories)
                    return Preview(match: match, changes: match.changes(to: ledger, categories: categories, today: today))
                }
            }.value
            isReading = false
            switch result {
            case .success(let found): preview = found
            case .failure(let error): problem = error.localizedDescription
            }
        }
    }

    private func save(_ changes: ImportChanges) {
        guard !changes.isEmpty else { return router.path = [] }
        isSaving = true
        Task {
            // Lets the button change before the work starts.
            try? await Task.sleep(for: .seconds(0.05))
            isSaving = false
            let old = store.backup()
            router.attempt {
                try store.apply(changes)
                router.path = store.toSet.isEmpty ? [] : [.balances]
                router.say(changes.added > 0 ? "\(counted(changes.added, "entry", "entries")) imported" : "Updated") { [backups, router] in
                    router.attempt {
                        try backups.restore(old)
                        router.path = []
                    }
                }
            }
        }
    }

    private func removeImported() {
        let old = store.backup()
        router.attempt {
            try store.removeImported()
            router.say("Imported entries removed") { [backups, router] in router.attempt { try backups.restore(old) } }
        }
    }
}

/// One account from the file, with its type and whose it is.
private struct OldAccountCard: View {
    private enum Choice: Hashable { case type(AccountGroup), existing(UUID) }

    @Environment(MoneyStore.self) private var store
    @Binding var account: ImportMatch.OldAccount

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                IconTile(symbol: group.symbol, color: group.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name).textStyle(.row).foregroundStyle(Color.textPrimary)
                    Text(detail).textStyle(.label).foregroundStyle(Color.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { choices }
                VStack(alignment: .leading, spacing: 10) { choices }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    @ViewBuilder private var choices: some View {
        Menu {
            Picker("New account", selection: choice) {
                ForEach([.bank, .creditCard] + AccountGroup.bankKinds.dropFirst(), id: \.self) { Label($0.title, systemImage: $0.symbol).tag(Choice.type($0)) }
            }
            if !store.ledger.accounts.isEmpty {
                Picker("Goes into", selection: choice) {
                    ForEach(store.ledger.accounts) { Label($0.name, systemImage: $0.group.symbol).tag(Choice.existing($0.id)) }
                }
            }
        } label: {
            ChipLabel(title: title, trailing: "chevron.up.chevron.down").fixedSize()
        }
        .accessibilityLabel("Type of \(account.name)")
        .accessibilityValue(title)
        if case .new(let group, let owner) = account.place {
            SegmentedPill(options: [Owner.mine, .family], selection: Binding { owner } set: { account.place = .new(group, $0) }) { $0 == .mine ? "Mine" : "Family" }
                .frame(minWidth: 130)
        }
    }

    private var choice: Binding<Choice> {
        Binding {
            switch account.place {
            case .existing(let id): .existing(id)
            case .new(let group, _): .type(group)
            }
        } set: { choice in
            var owner = Owner.mine
            if case .new(_, let old) = account.place { owner = old }
            account.place = switch choice {
            case .existing(let id): .existing(id)
            case .type(let group): .new(group, owner)
            }
        }
    }

    private var group: AccountGroup {
        switch account.place {
        case .existing(let id): store.ledger.account(id)?.group ?? .other
        case .new(let group, _): group
        }
    }

    private var title: String {
        if case .existing(let id) = account.place { "Goes into \(store.ledger.account(id)?.name ?? "")" } else { group.title }
    }

    private var detail: String {
        let entries = counted(account.entries, "entry", "entries")
        // An EMI that still runs ends in the future.
        guard account.lastDay <= store.today else { return entries }
        return "\(entries), last on \(account.lastDay.date().formatted(.dateTime.day().month(.abbreviated).year()))"
    }
}
