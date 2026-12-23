import MoneyCore
import MoneyStorage
import SwiftUI

/// Shows what is in a backup before it replaces everything.
struct RestoreSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    /// Not made here, because a card starts again when large text makes it scroll.
    let restorer: Restorer
    @State private var picksFolder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let opened = restorer.flow.opened {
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
                    Button(isRestoring ? "Restoring…" : "Restore") { Task { await restore() } }.buttonStyle(.pill()).disabled(isBusy)
                }
                .padding(.top, 4)
                .fileImporter(isPresented: $picksFolder, allowedContentTypes: [.folder]) { result in
                    switch result {
                    case .success(let folder): Task { await look(in: folder, missing: opened.missing.count) }
                    case .failure(let error): router.say(error.localizedDescription, isProblem: true)
                    }
                }
            } else if case .broken(let problem) = restorer.flow {
                title("Can't restore this file")
                Text(problem).textStyle(.body).foregroundStyle(Color.textPrimary)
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
            Button(isLooking ? "Looking…" : "Choose the folder") { picksFolder = true }.buttonStyle(.pill(.secondary)).disabled(isBusy)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    private var isLooking: Bool { if case .looking = restorer.flow { true } else { false } }

    private var isRestoring: Bool {
        switch restorer.flow {
        case .bringingPhotos, .restoring, .restored: true
        default: false
        }
    }

    private var isBusy: Bool { isLooking || isRestoring }

    private func look(in folder: URL, missing: Int) async {
        await restorer.send(.folderChosen(folder))
        guard case .found(let opened, _) = restorer.flow else { return }
        let count = missing - opened.missing.count
        if count == 0 { router.say("None of the photos are in this folder", isProblem: true) } else { router.say("\(counted(count, "photo", "photos")) found") }
    }

    /// With the year, because a backup can be old.
    private func full(_ day: Day) -> String { day.date().formatted(.dateTime.day().month(.abbreviated).year()) }

    private var replaced: String {
        if store.isEmpty { return "The app is empty, so nothing gets replaced." }
        let accounts = counted(store.ledger.accounts.count, "account", "accounts"), entries = counted(store.ledger.entries.count, "entry", "entries")
        return "This replaces everything in the app now, with \(accounts) and \(entries). The app keeps a copy, so you can go back."
    }

    private func restore() async {
        await restorer.send(.confirmed)
        switch restorer.flow {
        case .restored(_, let lost, let undo):
            router.found = nil
            // A page still open may be about something that is gone.
            router.path = []
            router.say(lost == 0 ? "Restored" : "Restored without \(counted(lost, "photo", "photos"))") { [store, router] in router.attempt { try store.send(undo) } }
        case .found(_, let problem?): router.say(problem, isProblem: true)
        default: break
        }
    }
}
