import Foundation

/// When the iPhone reminds of bills, balances, subscriptions and loans. Everything is off until the user turns it on.
public struct ReminderSettings: Codable, Hashable, Sendable {
    public var bills: Bool
    /// Zero for none before the due day.
    public var daysBefore: Int
    public var onDueDay: Bool
    public var balances: Bool
    /// Day of the month. A shorter month uses its last day.
    public var balanceDay: Int
    public var subscriptions: Bool
    /// Also how long before a renewal the app shows it in red, whether it reminds or not.
    public var renewalDaysBefore: Int
    /// Once more on the day before.
    public var dayBeforeRenewal: Bool
    /// Only when the account that pays an EMI won't have enough.
    public var loans: Bool
    public var hour: Int
    public var minute: Int

    public init(bills: Bool = false, daysBefore: Int = 3, onDueDay: Bool = true, balances: Bool = false, balanceDay: Int = 1,
                subscriptions: Bool = false, renewalDaysBefore: Int = 7, dayBeforeRenewal: Bool = true, loans: Bool = false, hour: Int = 9, minute: Int = 0) {
        self.bills = bills
        self.daysBefore = daysBefore
        self.onDueDay = onDueDay
        self.balances = balances
        self.balanceDay = balanceDay
        self.subscriptions = subscriptions
        self.renewalDaysBefore = renewalDaysBefore
        self.dayBeforeRenewal = dayBeforeRenewal
        self.loans = loans
        self.hour = hour
        self.minute = minute
    }

    /// Settings of an older version don't have everything yet. What is missing gets its usual value, so the rest stays.
    public init(from decoder: any Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self), usual = ReminderSettings()
        func value<Value: Decodable>(_ key: CodingKeys, or usual: Value) throws -> Value { try saved.decodeIfPresent(Value.self, forKey: key) ?? usual }
        self.init(bills: try value(.bills, or: usual.bills), daysBefore: try value(.daysBefore, or: usual.daysBefore), onDueDay: try value(.onDueDay, or: usual.onDueDay),
                  balances: try value(.balances, or: usual.balances), balanceDay: try value(.balanceDay, or: usual.balanceDay),
                  subscriptions: try value(.subscriptions, or: usual.subscriptions), renewalDaysBefore: try value(.renewalDaysBefore, or: usual.renewalDaysBefore),
                  dayBeforeRenewal: try value(.dayBeforeRenewal, or: usual.dayBeforeRenewal), loans: try value(.loans, or: usual.loans), hour: try value(.hour, or: usual.hour),
                  minute: try value(.minute, or: usual.minute))
    }

    public var isOn: Bool { bills || balances || subscriptions || loans }
}

/// One planned reminder. It holds no amount, because others can see a lock screen and the amount can still change.
public struct Reminder: Identifiable, Hashable, Sendable {
    public enum Subject: Hashable, Sendable {
        /// Cards whose bill is due on the same day.
        case bills(cardIDs: [UUID], due: Day)
        case balances
        /// Subscriptions that renew on the same day.
        case renewals(ruleIDs: [UUID], day: Day)
        /// The account that pays this loan won't have enough on the day of the EMI.
        case shortForLoan(UUID, emiDay: Day)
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
        case .shortForLoan(let id, let emiDay): "loan \(id.uuidString) \(emiDay.isoText) on \(day.isoText)"
        case .renewals(_, let renewal): "renewals \(renewal.isoText) on \(day.isoText)"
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
        if settings.subscriptions { subjects += renewals(settings, on: today) }
        if settings.loans {
            for loan in loans where account(loan.id)?.isHidden == false {
                guard let short = shortfall(of: loan.id, on: today) else { continue }
                subjects += [3, 1].map { (short.day.adding(days: -$0), .shortForLoan(loan.id, emiDay: short.day)) }
            }
        }
        let isLater = settings.hour * 60 + settings.minute > time
        return subjects.filter { $0.day > today || $0.day == today && isLater }
            .map { Reminder(about: $0.about, day: $0.day, hour: settings.hour, minute: settings.minute) }
            .sorted { ($0.day, $0.id) < ($1.day, $1.id) }
            .prefix(Reminder.most).map(\.self)
    }

    /// Two months of renewals, and the first of each however far away it is. The app may not be opened before that.
    private func renewals(_ settings: ReminderSettings, on today: Day) -> [(day: Day, about: Reminder.Subject)] {
        struct Key: Hashable { let day, renewal: Day }
        var found: [Key: [UUID]] = [:]
        for rule in subscriptions where !isPaused(rule) {
            let warning = rule.frequency.warningDays(settings.renewalDaysBefore)
            guard warning > 0 else { continue }
            for renewal in [rule.renewal] + rule.days(after: rule.renewal, through: today.adding(days: 62)) {
                for days in Set(settings.dayBeforeRenewal ? [warning, 1] : [warning]) { found[Key(day: renewal.adding(days: -days), renewal: renewal), default: []].append(rule.id) }
            }
        }
        return found.map { ($0.key.day, .renewals(ruleIDs: $0.value, day: $0.key.renewal)) }
    }
}
