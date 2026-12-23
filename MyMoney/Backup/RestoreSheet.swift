import MoneyCore
import MoneyStorage
import SwiftUI

/// The backup file the user picked. It isn't kept in its card, because a card starts again when large text makes it scroll.
@MainActor @Observable
final class FoundBackup {
    /// Nil when the file can't be restored.
    var opened: OpenedBackup?
    let problem: String
    var isLooking = false
    var restoring: Task<Void, Never>?

    init(_ opened: OpenedBackup) { (self.opened, problem) = (opened, "") }

    init(problem: String) { self.problem = problem }
}

/// Shows what is in a backup before it replaces everything.
struct RestoreSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Backups.self) private var backups
    @Environment(Router.self) private var router
    let found: FoundBackup
    @State private var picksFolder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let opened = found.opened {
                title("Restore this backup?")
                FittedScroll(limit: 420) {
                    VStack(alignment: .leading, spacing: 14) {
                        contents(opened)
                        if !opened.missing.isEmpty { missing(opened) }
                        Text(replaced).textStyle(.body).foregroundStyle(Color.textPrimary)
                    }
                }
                HStack(spacing: 10) {
                    Button("Cancel") { router.found = nil }.buttonStyle(.pill(.secondary))
                    Button(found.restoring == nil ? "Restore" : "Restoring…") { restore(opened) }.buttonStyle(.pill())
                        .disabled(found.restoring != nil || found.isLooking)
                }
                .padding(.top, 4)
                .fileImporter(isPresented: $picksFolder, allowedContentTypes: [.folder]) { result in
                    switch result {
                    case .success(let folder): look(for: opened, in: folder)
                    case .failure(let error): router.say(error.localizedDescription, isProblem: true)
                    }
                }
            } else {
                title("Can't restore this file")
                Text(found.problem).textStyle(.body).foregroundStyle(Color.textPrimary)
                Button("OK") { router.found = nil }.buttonStyle(.pill()).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func title(_ text: String) -> some View {
        Text(text).textStyle(.title).foregroundStyle(Color.textPrimary).padding(.trailing, 40).accessibilityAddTraits(.isHeader)
    }

    private func contents(_ opened: OpenedBackup) -> some View {
        let backup = opened.backup, summary = backup.summary
        return VStack(spacing: 8) {
            DetailLine(title: "Made", value: backup.madeAt.dayAndTime(today: store.today))
            DetailLine(title: "Accounts and cards", value: summary.accounts.formatted())
            DetailLine(title: "Entries", value: summary.entries.formatted())
            if let first = summary.firstDay, let last = summary.lastDay {
                DetailLine(title: "Dates", value: first == last ? full(first) : "\(full(first)) to \(full(last))")
            }
            DetailLine(title: "Categories", value: summary.categories.formatted())
            if opened.photoCount > 0 { DetailLine(title: "Photos", value: opened.photoCount.formatted()) }
        }
    }

    private func missing(_ opened: OpenedBackup) -> some View {
        let isOne = opened.missing.count == 1
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(counted(opened.missing.count, "photo isn't", "photos aren't")) on this iPhone. Daily backups keep photos in the “MyMoney photos” folder next to them. Choose that folder to bring \(isOne ? "it" : "them") back. Everything else is restored either way.")
                .textStyle(.body).foregroundStyle(Color.textPrimary)
            Button(found.isLooking ? "Looking…" : "Choose the folder") { picksFolder = true }
                .buttonStyle(.pill(.secondary))
                .disabled(found.isLooking || found.restoring != nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    private func look(for opened: OpenedBackup, in folder: URL) {
        found.isLooking = true
        Task {
            let result = await opened.looking(in: folder), count = opened.missing.count - result.missing.count
            (found.opened, found.isLooking) = (result, false)
            if count == 0 { router.say("None of the photos are in this folder", isProblem: true) } else { router.say("\(counted(count, "photo", "photos")) found") }
        }
    }

    /// With the year, because a backup can be old.
    private func full(_ day: Day) -> String { day.date().formatted(.dateTime.day().month(.abbreviated).year()) }

    private var replaced: String {
        if store.isEmpty { return "The app is empty, so nothing gets replaced." }
        let accounts = counted(store.ledger.accounts.count, "account", "accounts"), entries = counted(store.ledger.entries.count, "entry", "entries")
        return "This replaces everything in the app now, with \(accounts) and \(entries). The app keeps a copy, so you can go back."
    }

    private func restore(_ opened: OpenedBackup) {
        found.restoring = Task {
            // Lets the button change before the work starts.
            try? await Task.sleep(for: .seconds(0.05))
            // First, because some may still have to come from iCloud.
            let lost = await backups.bringPhotos(of: opened)
            guard !Task.isCancelled else { return }
            let old = store.backup()
            router.found = nil
            router.attempt {
                try backups.restore(opened.backup)
                // A page still open may be about something that is gone.
                router.path = []
                router.say(lost == 0 ? "Restored" : "Restored without \(counted(lost, "photo", "photos"))") { [backups, router] in router.attempt { try backups.restore(old) } }
            }
        }
    }
}
