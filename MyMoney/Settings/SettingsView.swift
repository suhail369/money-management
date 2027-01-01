import MoneyStorage
import SwiftUI

struct SettingsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(Backups.self) private var backups
    @Environment(Locker.self) private var locker
    @Environment(ReminderPlanner.self) private var reminders

    var body: some View {
        let method = LockMethod.current
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Settings").textStyle(.title).foregroundStyle(Color.textPrimary).accessibilityAddTraits(.isHeader)
                ChoiceRow(title: "Accounts and cards", detail: "Add, rename, reorder, hide or delete", symbol: "building.columns.fill", color: .iconBlue) {
                    router.path.append(.arrange)
                }
                if !store.figures.isEmpty {
                    ChoiceRow(title: "Update balances", detail: balancesDetail, symbol: "arrow.triangle.2.circlepath", color: .iconViolet) {
                        router.path.append(.balances)
                    }
                }
                ChoiceRow(title: "Categories", detail: "Your own names, emoji and sub-categories", symbol: "square.grid.2x2.fill", color: .iconOrange) {
                    router.path.append(.categories)
                }
                ChoiceRow(title: "Budget", detail: "What you plan to spend each month", symbol: "chart.pie.fill", color: .iconGreen) {
                    router.path.append(.budget)
                }
                ChoiceRow(title: "Card bills", detail: "What is due, statement and due days", symbol: "creditcard.fill", color: .iconBlack) {
                    router.path.append(.bills)
                }
                ChoiceRow(title: "Subscriptions", detail: subscriptionsDetail, symbol: "play.square.stack.fill", color: .iconViolet) {
                    router.path.append(.subscriptions)
                }
                ChoiceRow(title: "EMIs", detail: emisDetail, symbol: "calendar.badge.clock", color: .iconOrange) {
                    router.path.append(.emis)
                }
                ChoiceRow(title: "Loans", detail: loansDetail, symbol: "house.fill", color: .iconViolet) {
                    router.path.append(.loans)
                }
                ChoiceRow(title: "Repeating entries", detail: repeatsDetail, symbol: "repeat", color: .iconGreen) {
                    router.path.append(.repeats)
                }
                ChoiceRow(title: "Reminders", detail: reminders.settings.summary, symbol: "bell.fill", color: .iconOrange) {
                    router.path.append(.reminders)
                }
                AppearanceRow()
                ChoiceRow(title: "Import", detail: "Bank statements, and Money Manager", symbol: "square.and.arrow.down.fill", color: .iconBlue) {
                    router.path.append(.importing)
                }
                ChoiceRow(title: "Backup and export", detail: backupDetail, symbol: "externaldrive.fill", color: .iconViolet) {
                    router.path.append(.backup)
                }
                ChoiceRow(title: "\(method.name) lock", detail: locker.lock.isOn ? "On, \(locker.delay.title.lowercased())" : "Off", symbol: method.symbol, color: .iconBlack) {
                    router.path.append(.lock)
                }
                ChoiceRow(title: "Design gallery", detail: "Try other screens for a new entry", symbol: "paintpalette.fill", color: .iconBlack) {
                    router.path.append(.gallery)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 14)
        }
    }

    private var balancesDetail: String {
        let open = store.toSet.count
        return open == 0 ? "Every account and card in one list" : "\(open) still to set"
    }

    private var subscriptionsDetail: String {
        let count = store.ledger.subscriptions.count
        return count == 0 ? "When each one renews, and its price" : "\(count) in all, \(store.ledger.subscriptionTotals.perMonth.inWholeRupees.formatted()) a month"
    }

    private var emisDetail: String {
        let list = store.ledger.emis(on: store.today)
        return list.running.isEmpty ? "What you pay off monthly" : "\(list.running.count) running, \(list.left.inWholeRupees.formatted()) still to pay"
    }

    private var loansDetail: String {
        let owed = store.loanAccounts.filter { store.ledger.loan($0.id) != nil }.compactMap { store.ledger.owed(on: $0.id, store.today) }.filter { $0 > .zero }
        return owed.isEmpty ? "When each one closes, and how to pay less" : "\(owed.sum().inWholeRupees.formatted()) still to pay"
    }

    private var repeatsDetail: String {
        guard let next = store.repeatsInOrder.first else { return "Rent, salary and more" }
        return "\(store.title(of: next.entry)), \(store.ledger.isPaused(next) ? "paused" : "next \(next.next.title(today: store.today))")"
    }

    private var backupDetail: String {
        if backups.problem != nil { return "The last backup didn't work" }
        return backups.folderName.map { "Every day to \($0)" } ?? "Keep a copy off this iPhone, PDF, Excel, CSV"
    }
}
