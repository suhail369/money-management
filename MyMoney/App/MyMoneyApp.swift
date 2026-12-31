import MoneyStorage
import SwiftUI

@main
struct MyMoneyApp: App {
    @State private var storage = Storage.open()
    @State private var locker = Locker()
    @State private var reminders = ReminderPlanner()

    init() { Appearance.followWindows() }

    var body: some Scene {
        WindowGroup {
            switch storage {
            case .ready(let store, let backups): RootView().environment(store).environment(backups).environment(locker).environment(reminders)
            case .failed(let reason): StorageProblem(reason: reason) { storage = .open() }
            }
        }
    }
}

@MainActor
private enum Storage {
    case ready(MoneyStore, Backups)
    case failed(String)

    static func open() -> Storage {
        do {
            let folder = URL.applicationSupportDirectory
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            SharedFiles.clear()
            let store = try MoneyStore(container: MoneyStore.container(at: folder.appending(path: "MyMoney.store")))
            return .ready(store, Backups(store: store, folder: folder))
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}

/// Shown instead of an empty app, so unreadable data never looks like lost data.
private struct StorageProblem: View {
    let reason: String
    let onRetry: () -> Void

    var body: some View {
        EmptyState(symbol: "externaldrive.badge.exclamationmark", title: "Your data couldn't be opened",
                   message: "Nothing was deleted. Restart your iPhone and try again. Don't delete the app.\n\n\(reason)",
                   buttonTitle: "Try again", action: onRetry)
            .padding(Metrics.margin)
            .frame(maxHeight: .infinity)
            .background(Color.appBackground)
    }
}
