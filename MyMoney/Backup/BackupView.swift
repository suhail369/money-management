import MoneyCore
import MoneyStorage
import SwiftUI
import UniformTypeIdentifiers

/// Daily backups to a folder, a backup file to keep or restore, and tables for a spreadsheet.
struct BackupView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                DailyBackup()
                Files()
                Text("These files aren't locked. Anyone who has one can read it, so keep them somewhere private.")
                    .textStyle(.label).foregroundStyle(Color.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Backup and export")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DailyBackup: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Backups.self) private var backups
    @Environment(Router.self) private var router
    @State private var picksFolder = false

    var body: some View {
        TitledSection(title: "Daily backup") {
            VStack(alignment: .leading, spacing: 14) {
                if let folder = backups.folderName {
                    HStack(spacing: 12) {
                        IconTile(symbol: "folder.fill", color: .iconBlue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(folder).textStyle(.row).foregroundStyle(Color.textPrimary)
                            Text(status).textStyle(.label).foregroundStyle(Color.textSecondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    Text("Saves a copy of everything once a day, to a folder you pick. With a folder in iCloud Drive, your data is safe even if you lose this iPhone.")
                        .textStyle(.body).foregroundStyle(Color.textSecondary)
                }
                if let problem = backups.problem { Text(problem).textStyle(.label).foregroundStyle(Color.danger) }
                buttons
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
        .fileImporter(isPresented: $picksFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folder): Task { await backups.choose(folder) }
            case .failure(let error): router.say(error.localizedDescription, isProblem: true)
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        if backups.folderName == nil {
            Button("Choose a folder") { picksFolder = true }.buttonStyle(.pill())
        } else {
            if backups.problem != nil { Button("Try again") { Task { await backups.run() } }.buttonStyle(.pill()) }
            HStack(spacing: 10) {
                Button("Turn off") { backups.turnOff() }.buttonStyle(.pill(.secondary))
                Button("Change folder") { picksFolder = true }.buttonStyle(.pill(.secondary))
            }
        }
    }

    private var status: String {
        if backups.isRunning { return "Saving a backup…" }
        if let date = backups.lastDate { return "Last backup: \(date.dayAndTime(today: store.today))" }
        return store.isEmpty ? "Starts when you add something" : "No backup yet"
    }
}

private struct Files: View {
    private enum Kind { case backup, excel, csv }
    private struct Shared: Identifiable { let id = UUID(), file: URL }

    @Environment(MoneyStore.self) private var store
    @Environment(Backups.self) private var backups
    @Environment(Router.self) private var router
    @State private var making: Kind?
    @State private var shared: Shared?
    @State private var picksBackup = false
    /// Its card is shown once the file was read.
    @State private var opening: Restorer?

    var body: some View {
        let entries = store.ledger.entries.count
        VStack(alignment: .leading, spacing: 28) {
            TitledSection(title: "Backup file") {
                VStack(spacing: 12) {
                    row("Save a backup file", store.isEmpty ? "Nothing to back up yet" : "Everything in the app, to restore here or on a new iPhone",
                        "square.and.arrow.up", .iconViolet, .backup, isEmpty: store.isEmpty)
                    ChoiceRow(title: "Restore a backup", detail: opening != nil ? "Reading the file…" : "You see what's inside before anything changes",
                              symbol: "clock.arrow.circlepath", color: .iconOrange) { picksBackup = true }
                        .disabled(opening != nil)
                    if let copy = backups.safetyCopy {
                        ChoiceRow(title: "Go back to before the restore", detail: "The app still has a copy of what was replaced",
                                  symbol: "arrow.uturn.backward", color: .iconBlack) { open(copy) }
                            .disabled(opening != nil)
                    }
                }
            }
            TitledSection(title: "Report") {
                ChoiceRow(title: "PDF report", detail: store.ledger.activity.isEmpty ? "No entries to report yet" : "A month, year or any dates, to read, print or share",
                          symbol: "doc.richtext.fill", color: .iconOrange) { router.sheet = .report(nil) }
                    .disabled(store.ledger.activity.isEmpty)
            }
            TitledSection(title: "Spreadsheet") {
                VStack(spacing: 12) {
                    row("Excel", entries == 0 ? "No entries to export yet" : "\(counted(entries, "entry", "entries")), and your accounts as they are today",
                        "tablecells.fill", .iconGreen, .excel, isEmpty: entries == 0)
                    row("CSV", entries == 0 ? "No entries to export yet" : "\(counted(entries, "entry", "entries")), for any other program",
                        "doc.text.fill", .iconBlue, .csv, isEmpty: entries == 0)
                }
            }
        }
        .fileImporter(isPresented: $picksBackup, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let file): open(file)
            case .failure(let error): router.say(error.localizedDescription, isProblem: true)
            }
        }
        .sheet(item: $shared) { ShareSheet(file: $0.file).presentationDetents([.medium, .large]).ignoresSafeArea() }
    }

    private func row(_ title: String, _ detail: String, _ symbol: String, _ color: Color, _ kind: Kind, isEmpty: Bool) -> some View {
        ChoiceRow(title: title, detail: making == kind ? "Getting it ready…" : detail, symbol: symbol, color: color) { make(kind) }
            .disabled(isEmpty || making != nil)
    }

    /// Thousands of entries take a moment, so the file is made in the background.
    private func make(_ kind: Kind) {
        making = kind
        let backup = store.backup(), photos = store.photos, export = (ledger: store.ledger, categories: store.categories), today = store.today
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result {
                    switch kind {
                    case .backup: return try SharedFiles.make(BackupFolder.fileName(today)) { try Backups.write(backup, photos: photos, to: $0) }
                    case .excel, .csv:
                        let table = LedgerExport(ledger: export.ledger, categories: export.categories, today: today)
                        return try SharedFiles.save(kind == .excel ? table.excel() : table.csv, name: "\(today.isoText) MyMoney.\(kind == .excel ? "xlsx" : "csv")")
                    }
                }
            }.value
            making = nil
            switch result {
            case .success(let file): shared = Shared(file: file)
            case .failure(let error): router.say(error.localizedDescription, isProblem: true)
            }
        }
    }

    private func open(_ file: URL) {
        let restorer = Restorer(backups: backups)
        opening = restorer
        Task {
            await restorer.send(.fileChosen(file))
            (router.found, opening) = (restorer, nil)
        }
    }
}

/// Files waiting to be shared. They hold everything about the user's money, so none is kept.
enum SharedFiles {
    private static var folder: URL { FileManager.default.temporaryDirectory.appending(path: "Shared") }

    static func save(_ data: Data, name: String) throws -> URL { try make(name) { try data.write(to: $0, options: .atomic) } }

    static func make(_ name: String, _ write: (URL) throws -> Void) throws -> URL {
        clear()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: name)
        try write(file)
        return file
    }

    static func clear() { try? FileManager.default.removeItem(at: folder) }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let file: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, _, _, _ in SharedFiles.clear() }
        return sheet
    }

    func updateUIViewController(_ sheet: UIActivityViewController, context: Context) {}
}

extension Date {
    /// Such as `Today, 4:10 PM`.
    func dayAndTime(today: Day) -> String { "\(Day(self).title(today: today)), \(formatted(date: .omitted, time: .shortened))" }
}

/// Such as `1 entry` or `12 entries`.
func counted(_ number: Int, _ one: String, _ many: String) -> String { "\(number.formatted()) \(number == 1 ? one : many)" }
