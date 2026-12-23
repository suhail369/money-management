import Foundation

/// When the iPhone reminds of bills and balances. Everything is off until the user turns it on.
public struct ReminderSettings: Codable, Hashable, Sendable {
    public var bills: Bool
    /// Zero for none before the due day.
    public var daysBefore: Int
    public var onDueDay: Bool
    public var balances: Bool
    /// Day of the month. A shorter month uses its last day.
    public var balanceDay: Int
    public var hour: Int
    public var minute: Int

    public init(bills: Bool = false, daysBefore: Int = 3, onDueDay: Bool = true, balances: Bool = false, balanceDay: Int = 1, hour: Int = 9, minute: Int = 0) {
        self.bills = bills
        self.daysBefore = daysBefore
        self.onDueDay = onDueDay
        self.balances = balances
        self.balanceDay = balanceDay
        self.hour = hour
        self.minute = minute
    }

    public var isOn: Bool { bills || balances }
}

/// One planned reminder. It holds no amount, because others can see a lock screen and the amount can still change.
public struct Reminder: Identifiable, Hashable, Sendable {
    public enum Subject: Hashable, Sendable {
        /// Cards whose bill is due on the same day.
        case bills(cardIDs: [UUID], due: Day)
        case balances
    }

    /// The iPhone keeps 64 for each app and may drop any above that.
    static let most = 60

    public let about: Subject
    public let day: Day
    public let hour: Int
    public let minute: Int

    public var id: String {
        switch about {
        case .bills(_, let due): "bills \(due.isoText) on \(day.isoText)"
        case .balances: "balances \(day.isoText)"
        }
    }
}

extension Ledger {
    /// Every reminder to plan now, soonest first. `time` is in minutes since midnight.
    public func reminders(_ settings: ReminderSettings, on today: Day, after time: Int) -> [Reminder] {
        var subjects: [(day: Day, about: Reminder.Subject)] = []
        if settings.bills {
            let unpaid = billsAhead(on: today).filter { $0.bill.status == .due }
            for (due, bills) in Dictionary(grouping: unpaid, by: \.bill.dueDay) {
                let about = Reminder.Subject.bills(cardIDs: bills.map(\.card.id), due: due)
                if settings.daysBefore > 0 { subjects.append((due.adding(days: -settings.daysBefore), about)) }
                if settings.onDueDay { subjects.append((due, about)) }
            }
        }
        if settings.balances, accounts.contains(where: { !$0.isHidden }) {
            subjects += (0...3).map { (BillDays.day(settings.balanceDay, in: today.inMonth.adding($0)), .balances) }
        }
        let isLater = settings.hour * 60 + settings.minute > time
        return subjects.filter { $0.day > today || $0.day == today && isLater }
            .map { Reminder(about: $0.about, day: $0.day, hour: settings.hour, minute: settings.minute) }
            .sorted { ($0.day, $0.id) < ($1.day, $1.id) }
            .prefix(Reminder.most).map(\.self)
    }
}
