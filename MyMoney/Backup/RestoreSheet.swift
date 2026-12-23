import MoneyCore
import MoneyStorage
import SwiftUI

/// What the file the user picked turned out to be.
enum FoundBackup {
    case backup(Backup)
    case problem(String)
}

/// Shows what is in a backup before it replaces everything.
struct RestoreSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Backups.self) private var backups
    @Environment(Router.self) private var router
    let found: FoundBackup
    @State private var isRestoring = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch found {
            case .backup(let backup):
                title("Restore this backup?")
                FittedScroll(limit: 420) {
                    VStack(alignment: .leading, spacing: 14) {
                        contents(backup)
                        Text(replaced).textStyle(.body).foregroundStyle(Color.textPrimary)
                    }
                }
                HStack(spacing: 10) {
                    Button("Cancel") { router.found = nil }.buttonStyle(.pill(.secondary))
                    Button(isRestoring ? "Restoring…" : "Restore") { restore(backup) }.buttonStyle(.pill())
                }
                .disabled(isRestoring)
                .padding(.top, 4)
            case .problem(let problem):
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

    private func contents(_ backup: Backup) -> some View {
        let summary = backup.summary
        return VStack(spacing: 8) {
            DetailLine(title: "Made", value: backup.madeAt.dayAndTime(today: store.today))
            DetailLine(title: "Accounts and cards", value: summary.accounts.formatted())
            DetailLine(title: "Entries", value: summary.entries.formatted())
            if let first = summary.firstDay, let last = summary.lastDay {
                DetailLine(title: "Dates", value: first == last ? full(first) : "\(full(first)) to \(full(last))")
            }
            DetailLine(title: "Categories", value: summary.categories.formatted())
        }
    }

    /// With the year, because a backup can be old.
    private func full(_ day: Day) -> String { day.date().formatted(.dateTime.day().month(.abbreviated).year()) }

    private var replaced: String {
        if store.isEmpty { return "The app is empty, so nothing gets replaced." }
        let accounts = counted(store.ledger.accounts.count, "account", "accounts"), entries = counted(store.ledger.entries.count, "entry", "entries")
        return "This replaces everything in the app now, with \(accounts) and \(entries). The app keeps a copy, so you can go back."
    }

    private func restore(_ backup: Backup) {
        isRestoring = true
        Task {
            // Lets the button change before the work starts.
            try? await Task.sleep(for: .seconds(0.05))
            let old = store.backup()
            router.found = nil
            router.attempt {
                try backups.restore(backup)
                // A page still open may be about something that is gone.
                router.path = []
                router.say("Restored") { [backups, router] in router.attempt { try backups.restore(old) } }
            }
        }
    }
}
