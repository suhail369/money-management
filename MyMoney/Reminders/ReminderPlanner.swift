import MoneyCore
import MoneyStorage
import Observation
import UIKit
import UserNotifications

/// Plans reminders on this iPhone, without a server, and opens the right page when one is tapped.
@MainActor @Observable
final class ReminderPlanner: NSObject {
    private static let key = "reminders"

    var settings: ReminderSettings {
        didSet { defaults.set(try? JSONEncoder().encode(settings), forKey: Self.key) }
    }
    /// The user said no to notifications, or turned them off in the iPhone's settings.
    private(set) var isRefused = false
    /// Where a tapped reminder leads, until the app has gone there.
    var tapped: Page?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var planning: Task<Void, Never>?
    @ObservationIgnored private weak var store: MoneyStore?

    /// Made while the app starts, because iOS only passes on the tap that opened the app to someone who is already listening.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(ReminderSettings.self, from: $0) } ?? ReminderSettings()
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    /// The iPhone only asks the first time. After that it answers by itself. It refuses everything planned before the user said yes, so plan again.
    func askPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await checkPermission()
        if !isRefused, let store { plan(for: store) }
    }

    func checkPermission() async {
        isRefused = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// Call after every change, and each time the app opens. One plan at a time, so an old one never overwrites a newer one.
    func plan(for store: MoneyStore) {
        self.store = store
        let settings = settings, before = planning
        before?.cancel()
        planning = Task {
            await before?.value
            guard !Task.isCancelled else { return }
            let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
            let wanted = settings.isOn ? store.ledger.reminders(settings, on: Day(Date()), after: (now.hour ?? 0) * 60 + (now.minute ?? 0)) : []
            let requests = wanted.map { request(for: $0, in: store.ledger) }
            let center = UNUserNotificationCenter.current(), ids = Set(requests.map(\.identifier))
            // Old ones go first, so there are never more than the iPhone keeps.
            center.removePendingNotificationRequests(withIdentifiers: await center.pendingNotificationRequests().map(\.identifier).filter { !ids.contains($0) })
            for request in requests { try? await center.add(request) }
            if settings.isOn { await checkPermission() }
        }
    }

    /// Opening the app shows everything they said.
    func clearShown() { UNUserNotificationCenter.current().removeAllDeliveredNotifications() }

    private func request(for reminder: Reminder, in ledger: Ledger) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        (content.title, content.body) = reminder.text(in: ledger)
        content.sound = .default
        content.userInfo = switch reminder.about {
        case .bills(let ids, _): ids.count == 1 ? ["bill": ids[0].uuidString] : ["bills": true]
        case .balances: ["balances": true]
        case .renewals: ["renewals": true]
        case .shortForLoan(let id, _): ["loan": id.uuidString]
        }
        let day = reminder.day
        let time = DateComponents(calendar: Calendar(identifier: .gregorian), year: day.year, month: day.month, day: day.day, hour: reminder.hour, minute: reminder.minute)
        return UNNotificationRequest(identifier: reminder.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: false))
    }
}

/// With completion handlers, not `async`: iOS calls these on the main thread and closes the app when the answer comes from another one.
extension ReminderPlanner: @preconcurrency UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        func id(_ key: String) -> UUID? { (info[key] as? String).flatMap(UUID.init) }
        tapped = id("bill").map { .bill($0) } ?? id("loan").map { .account($0) } ?? (info["bills"] != nil ? .bills : info["renewals"] != nil ? .subscriptions : .balances)
        completionHandler()
    }
}

extension Reminder {
    /// Never an amount, because others can see a lock screen.
    func text(in ledger: Ledger) -> (title: String, body: String) {
        switch about {
        case .balances: return ("Check your balances", "Compare each account and card with your bank apps.")
        case .bills(let ids, let due):
            let names = ids.compactMap { ledger.account($0)?.name }
            let what = day == due ? "Tap to see it, or to mark it as paid." : "Pay by \(due.nearTitle)."
            return ("\(names.count == 1 ? names[0] : "\(names.count) cards") \(names.count == 1 ? "is" : "are") due \(when(due))", [list(names), what].compactMap(\.self).joined(separator: " "))
        case .shortForLoan(let id, let emiDay):
            let rule = ledger.emiRule(of: id), account = rule.flatMap { ledger.account($0.entry.accountID)?.name } ?? "Your account"
            return ("\(account) is short for your EMI", "\(ledger.account(id)?.name ?? "Your loan") is due \(when(emiDay)). Move money before \(emiDay.nearTitle).")
        case .renewals(let ids, let renewal):
            let rules = ids.compactMap { id in ledger.repeats.first { $0.id == id } }, names = rules.map(\.entry.note), isOne = names.count == 1
            let rises = rules.contains { $0.discountEnd == renewal }
            let what = isOne ? "\(!rises ? "It renews" : rules[0].isFree ? "The free time ends" : "The price goes up") on \(renewal.nearTitle)." : "They renew on \(renewal.nearTitle)\(rises ? ", at least one at a higher price" : "")."
            let advice = "Cancel before then if you don't need \(isOne ? "it" : "them")."
            return ("\(isOne ? names[0] : "\(names.count) subscriptions") \(isOne ? "renews" : "renew") \(when(renewal))", [list(names), what, advice].compactMap(\.self).joined(separator: " "))
        }
    }

    private func when(_ other: Day) -> String {
        switch day.days(until: other) {
        case 0: "today"
        case 1: "tomorrow"
        case let days: "in \(days) days"
        }
    }

    /// Nil for a single one, which the title names.
    private func list(_ names: [String]) -> String? { names.count == 1 ? nil : names.formatted(.list(type: .and)) + "." }
}
