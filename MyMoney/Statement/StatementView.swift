import MoneyCore
import MoneyStorage
import SwiftUI

/// Compares a bank's or card's statement with the entries here: choose the account and the file, then see what is missing.
struct StatementView: View {
    private struct Opened { let file: StatementFile, columns: StatementColumns, statement: Statement }

    @Environment(MoneyStore.self) private var store
    /// The accounts to choose from. Empty for all.
    let accountIDs: Set<UUID>
    @State private var chosen: UUID?
    @State private var opened: Opened?
    /// A file whose columns the user has to name first, or wants to name again.
    @State private var unclear: UnclearFile?
    @State private var apart: Set<StatementMatch.Link> = []
    @State private var problem: String?
    @State private var picksFile = false
    @State private var picksAccount = false
    @State private var isReading = false
    @State private var scroll = ScrollPosition(edge: .top)

    /// Cash has no statement.
    private var accounts: [Account] {
        store.ledger.accounts.filter { accountIDs.isEmpty ? !$0.isHidden && $0.group != .cash : accountIDs.contains($0.id) }
    }
    private var account: Account? { accounts.count == 1 ? accounts.first : accounts.first { $0.id == chosen } }

    var body: some View {
        ScrollView {
            if let account, let opened {
                StatementResult(statement: opened.statement, account: account, apart: $apart) { picksFile = true } onColumns: {
                    unclear = UnclearFile(file: opened.file, columns: opened.columns)
                }
            } else {
                start.padding(.horizontal, Metrics.margin).padding(.vertical, 14)
            }
        }
        .scrollPosition($scroll)
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle(account.map { "\($0.name) statement" } ?? "Check a statement")
        .navigationBarTitleDisplayMode(.inline)
        // Banks give their files all kinds of endings, so the content decides.
        .fileImporter(isPresented: $picksFile, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let file): read(file)
            case .failure(let error): problem = error.localizedDescription
            }
        }
        .floatingSheet(isPresented: $picksAccount) {
            AccountPicker(title: "Whose statement is it?", selected: chosen, excluded: nil, only: Set(accounts.map(\.id))) { id in
                (chosen, picksAccount) = (id, false)
            }
        }
        .sheet(item: $unclear) { unclear in
            StatementColumnsForm(file: unclear.file, columns: unclear.columns) { try use(unclear.file, $0, remembers: true) }.appSheet()
        }
    }

    // MARK: Before a file is chosen

    private var start: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconTile(symbol: "doc.text.magnifyingglass", color: .iconBlue)
                Text("Find what you forgot").textStyle(.row).foregroundStyle(Color.textPrimary)
            }
            Text("Download a statement from your bank's website as Excel or CSV and save it in Files. Then choose it here. The app compares it with your entries and shows what's missing. Nothing is added unless you save it.")
                .textStyle(.body).foregroundStyle(Color.textSecondary)
            if accounts.count != 1 {
                ChoiceRow(title: account?.name ?? "Choose the account", detail: "The one this statement is for", symbol: account?.group.symbol ?? "building.columns.fill",
                          color: account?.group.color ?? .iconBlack) { picksAccount = true }
            }
            if let problem { Text(problem).textStyle(.label).foregroundStyle(Color.danger) }
            Button(isReading ? "Reading the file…" : "Choose the file") { picksFile = true }
                .buttonStyle(.pill(account == nil ? .blocked : .primary)).disabled(isReading || account == nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: Work

    /// A long statement takes a moment, so it is read in the background.
    private func read(_ url: URL) {
        guard let account else { return }
        let isDebt = account.group.statementCountsDebt
        (isReading, problem) = (true, nil)
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result {
                    let file = try StatementFile(data: PickedFile.contents(of: url)), columns = StatementMemory.columns(for: file, isDebt: isDebt) ?? file.columns(isDebt: isDebt)
                    return (file, columns, columns.isClear ? try file.statement(columns, isDebt: isDebt) : nil)
                }
            }.value
            isReading = false
            switch result {
            case .success(let (file, columns, statement?)): show(Opened(file: file, columns: columns, statement: statement))
            case .success(let (file, columns, nil)): unclear = UnclearFile(file: file, columns: columns)
            case .failure(let error):
                (opened, problem) = (nil, error.localizedDescription)
                scroll.scrollTo(edge: .top)
            }
        }
    }

    private func use(_ file: StatementFile, _ columns: StatementColumns, remembers: Bool) throws {
        guard let account else { return }
        let isDebt = account.group.statementCountsDebt
        show(Opened(file: file, columns: columns, statement: try file.statement(columns, isDebt: isDebt)))
        if remembers { StatementMemory.keep(columns, for: file, isDebt: isDebt) }
    }

    private func show(_ new: Opened) {
        (opened, apart, problem) = (new, [], nil)
        scroll.scrollTo(edge: .top)
    }
}

/// Columns chosen by hand, for the next file with the same titles.
private enum StatementMemory {
    private static let key = "statement.columns"

    private static func name(_ file: StatementFile, _ isDebt: Bool) -> String { ([isDebt ? "owed" : "bank"] + file.titles).joined(separator: "\t") }

    static func columns(for file: StatementFile, isDebt: Bool) -> StatementColumns? {
        let data = UserDefaults.standard.dictionary(forKey: key)?[name(file, isDebt)] as? Data
        return data.flatMap { try? JSONDecoder().decode(StatementColumns.self, from: $0) }
    }

    static func keep(_ columns: StatementColumns, for file: StatementFile, isDebt: Bool) {
        var all = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        all[name(file, isDebt)] = try? JSONEncoder().encode(columns)
        UserDefaults.standard.set(all, forKey: key)
    }
}
