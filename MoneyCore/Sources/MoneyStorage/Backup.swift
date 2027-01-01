import Foundation
import MoneyCore

public enum BackupError: LocalizedError, Equatable {
    case notABackup, tooNew, damaged, notSaved

    public var errorDescription: String? {
        switch self {
        case .notABackup: "This isn't a MyMoney backup. Nothing was changed."
        case .tooNew: "This backup was made by a newer version of the app. Update the app, then try again. Nothing was changed."
        case .damaged: "This backup is damaged. Nothing was changed. Try an older one."
        case .notSaved: "The backup didn't reach the folder in one piece. Check that there is room, then try again."
        }
    }
}

/// Everything the app stores, and when it was read.
@dynamicMemberLookup
public struct Backup: Equatable, Sendable {
    public struct Summary: Equatable, Sendable {
        public let accounts, entries, categories: Int
        /// Days of the first and last entry.
        public let firstDay, lastDay: Day?
    }

    public internal(set) var madeAt: Date
    var state = MoneyState()

    public internal(set) subscript<Part>(dynamicMember part: WritableKeyPath<MoneyState, Part>) -> Part {
        get { state[keyPath: part] }
        set { state[keyPath: part] = newValue }
    }

    public var summary: Summary {
        let days = state.entries.map(\.day)
        return Summary(accounts: state.accounts.count, entries: state.entries.count, categories: state.categories.count, firstDay: days.min(), lastDay: days.max())
    }

    var photoIDs: Set<UUID> { state.photoIDs }
}

// MARK: - File

extension Backup {
    public static let fileExtension = "mymoneybackup"
    /// The backup inside a file that has the pictures too.
    static let nameInside = "MyMoney.\(fileExtension)"

    /// Reads and checks a whole file. Anything wrong with it is found here, before a restore changes anything.
    public init(data file: Data) throws {
        if Packing.isZip(file) {
            guard let archive = try? Packing.Archive(file) else { throw BackupError.damaged }
            guard archive.names.contains(Self.nameInside) else { throw BackupError.notABackup }
            guard let backup = try? archive.content(Self.nameInside), !Packing.isZip(backup) else { throw BackupError.damaged }
            self = try Backup(data: backup)
            return
        }
        var data = file
        if Packing.isGzip(file) {
            do { data = try Packing.gunzip(file) } catch { throw BackupError.damaged }
        }
        guard let header = try? JSONDecoder().decode(BackupFile.Header.self, from: data), header.format == BackupFile.format else { throw BackupError.notABackup }
        guard header.version <= BackupFile.version else { throw BackupError.tooNew }
        guard let content = try? JSONDecoder().decode(BackupFile.self, from: data) else { throw BackupError.damaged }
        self.init(madeAt: content.madeAt, state: try MoneyState(content))
    }

    /// The file, already read back once. A backup that can't be restored must not look like one.
    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try Packing.gzip(encoder.encode(BackupFile(self)))
        guard try Backup(data: data) == self else { throw BackupError.damaged }
        return data
    }
}

// MARK: - Layout of the file

/// Written with its own names, so renaming something in the app never makes old backups unreadable.
/// A new field must be optional here. Raise `version` only when an older app would misread the file.
private struct BackupFile: Codable {
    static let format = "MyMoney backup"
    /// 2 added what was bought on EMI.
    static let version = 2

    struct Header: Codable { let format: String, version: Int }

    struct AccountRow: Codable {
        let id: UUID, name: String, group: AccountGroup, owner: Owner, isHidden: Bool, creditLimit: Int64, limitGroupID: UUID?
        /// All three or none.
        let statementDay: Int?, dueDay: Int?, billsSince: Int?
        let isOffHome: Bool?
    }
    struct LimitGroupRow: Codable { let id: UUID, name: String, limit: Int64 }
    struct CheckpointRow: Codable {
        let id: UUID, kind: String, targetID: UUID, day: Int, at: Date, amount: Int64, correction: Int64?
    }
    struct EntryRow: Codable {
        let id: UUID, kind: EntryKind, day: Int, createdAt: Date, amount: Int64, fee: Int64
        let accountID: UUID, toAccountID: UUID?, categoryID: UUID?, note: String, details: String
        let fromCheckpointID: UUID?, isInFromFigure: Bool, toCheckpointID: UUID?, isInToFigure: Bool
        let emiPlanID: UUID?, emiNumber: Int, repeatID: UUID?, isImported: Bool
        /// Both or none.
        let originalAmount: Int64?, originalCurrency: String?
        let photoIDs: [UUID]?
    }
    struct EMIPlanRow: Codable {
        let id: UUID, cardID: UUID, price: Int64, instalment: Int64, count: Int, firstDay: Int, purchaseDay: Int, createdAt: Date
        let categoryID: UUID?, note: String, details: String, checkpointID: UUID?, isInFigure: Bool, isImported: Bool, photoIDs: [UUID]?
        let skipped: [Int]?
    }
    /// What a repeat or a star adds.
    struct TemplateRow: Codable {
        let kind: EntryKind, amount: Int64, fee: Int64, accountID: UUID, toAccountID: UUID?, categoryID: UUID?, note: String, details: String

        init(_ entry: EntryTemplate) {
            (kind, amount, fee, accountID) = (entry.kind, entry.amount.paise, entry.fee.paise, entry.accountID)
            (toAccountID, categoryID, note, details) = (entry.toAccountID, entry.categoryID, entry.note, entry.details)
        }
    }
    struct RepeatRow: Codable {
        let id: UUID, createdAt: Date, frequency: Frequency, start: Int, doneThrough: Int, entry: TemplateRow
        /// Only for a subscription. The last two both or none.
        let since: Int?, fullPrice: Int64?, fullPriceFrom: Int?
        let email: String?, notes: String?
        /// Only for one that ends on a day.
        let last: Int?
    }
    struct PastSubscriptionRow: Codable {
        let id: UUID, name: String, since: Int, cancelled: Int?, paidUntil: Int?, price: Int64, renewalPrice: Int64?, frequency: Frequency?
        let email: String?, notes: String?, accountID: UUID?, categoryID: UUID?
    }
    struct LoanRow: Codable {
        let id: UUID, sanctioned: Int64?, disbursed: Int64
        /// The day and the rate in hundredths of a percent.
        let rates: [[Int]]
        let emi: Int64, emiDay: Int, firstEMI: Int?, bankMonths: Int?, bankMonthsOn: Int?
        /// Both or none.
        let checkpointID: UUID?, hasInterest: Bool?
        let history: [LoanLineRow]?
    }
    struct LoanLineRow: Codable { let day: Int, kind: String, amount: Int64, isWorkedOut: Bool? }
    struct StarRow: Codable { let id: UUID, addedAt: Date, entry: TemplateRow }
    struct CategoryRow: Codable {
        let id: UUID, name: String, emoji: String, kind: CategoryKind, parentID: UUID?, breaksStreak: Bool
    }
    struct BillRow: Codable { let cardID: UUID, month: Int, amount: Int64?, dueDay: Int?, isPaid: Bool }
    struct BudgetRow: Codable { let categoryID: UUID?, month: Int, amount: Int64 }
    struct RewardRow: Codable { let days: Int, streakStart: Int }

    let format: String, version: Int, madeAt: Date
    let accounts: [AccountRow], limitGroups: [LimitGroupRow], checkpoints: [CheckpointRow], entries: [EntryRow]
    let categories: [CategoryRow], budgets: [BudgetRow], noSpendDays: [Int], rewards: [RewardRow], emiPlans: [EMIPlanRow]?, bills: [BillRow]?
    let repeats: [RepeatRow]?, stars: [StarRow]?, pastSubscriptions: [PastSubscriptionRow]?, loans: [LoanRow]?

    init(_ backup: Backup) {
        (format, version, madeAt) = (Self.format, Self.version, backup.madeAt)
        accounts = backup.accounts.map {
            AccountRow(id: $0.id, name: $0.name, group: $0.group, owner: $0.owner, isHidden: $0.isHidden, creditLimit: $0.creditLimit.paise, limitGroupID: $0.limitGroupID,
                       statementDay: $0.billDays?.statement, dueDay: $0.billDays?.due, billsSince: $0.billDays?.since.stored,
                       isOffHome: $0.isOffHome ? true : nil)
        }
        limitGroups = backup.groups.map { LimitGroupRow(id: $0.id, name: $0.name, limit: $0.limit.paise) }
        checkpoints = backup.checkpoints.map {
            let target = $0.target.stored
            return CheckpointRow(id: $0.id, kind: target.kind, targetID: target.id, day: $0.day.stored, at: $0.at, amount: $0.amount.paise,
                                 correction: backup.corrections[$0.id]?.paise)
        }
        entries = backup.entries.map {
            EntryRow(id: $0.id, kind: $0.kind, day: $0.day.stored, createdAt: $0.createdAt, amount: $0.amount.paise, fee: $0.fee.paise,
                     accountID: $0.accountID, toAccountID: $0.toAccountID, categoryID: $0.categoryID, note: $0.note, details: $0.details,
                     fromCheckpointID: $0.fromChoice?.checkpointID, isInFromFigure: $0.fromChoice?.isIncluded ?? false,
                     toCheckpointID: $0.toChoice?.checkpointID, isInToFigure: $0.toChoice?.isIncluded ?? false,
                     emiPlanID: $0.emi?.planID, emiNumber: $0.emi?.number ?? 0, repeatID: $0.repeatID, isImported: $0.isImported,
                     originalAmount: $0.original?.thousandths, originalCurrency: $0.original?.code, photoIDs: $0.photoIDs.isEmpty ? nil : $0.photoIDs)
        }
        categories = backup.categories.map {
            CategoryRow(id: $0.id, name: $0.name, emoji: $0.emoji, kind: $0.kind, parentID: $0.parentID, breaksStreak: $0.breaksStreak)
        }
        emiPlans = backup.plans.map {
            EMIPlanRow(id: $0.id, cardID: $0.cardID, price: $0.purchasePrice.paise, instalment: $0.instalmentAmount.paise, count: $0.count,
                       firstDay: $0.firstDay.stored, purchaseDay: $0.purchaseDay.stored, createdAt: $0.createdAt, categoryID: $0.categoryID, note: $0.note,
                       details: $0.details, checkpointID: $0.choice?.checkpointID, isInFigure: $0.choice?.isIncluded ?? false, isImported: $0.isImported,
                       photoIDs: $0.photoIDs.isEmpty ? nil : $0.photoIDs, skipped: $0.skipped.isEmpty ? nil : $0.skipped.sorted())
        }
        bills = backup.billAnswers.map { BillRow(cardID: $0.cardID, month: $0.month.stored, amount: $0.amount?.paise, dueDay: $0.dueDay?.stored, isPaid: $0.isPaid) }
        repeats = backup.repeats.map {
            RepeatRow(id: $0.id, createdAt: $0.createdAt, frequency: $0.frequency, start: $0.start.stored, doneThrough: $0.doneThrough.stored, entry: TemplateRow($0.entry),
                      since: $0.subscription?.since.stored, fullPrice: $0.subscription?.discount?.fullPrice.paise, fullPriceFrom: $0.subscription?.discount?.from.stored,
                      email: $0.subscription?.email.nonEmpty, notes: $0.subscription?.notes.nonEmpty, last: $0.last?.stored)
        }
        stars = backup.stars.map { StarRow(id: $0.id, addedAt: $0.addedAt, entry: TemplateRow($0.entry)) }
        pastSubscriptions = backup.pastSubscriptions.map {
            PastSubscriptionRow(id: $0.id, name: $0.name, since: $0.since.stored, cancelled: $0.cancelled?.stored, paidUntil: $0.paidUntil?.stored, price: $0.price.paise,
                                renewalPrice: $0.renewalPrice?.paise, frequency: $0.frequency, email: $0.email.nonEmpty, notes: $0.notes.nonEmpty,
                                accountID: $0.accountID, categoryID: $0.categoryID)
        }
        loans = backup.loans.map {
            LoanRow(id: $0.id, sanctioned: $0.sanctioned?.paise, disbursed: $0.disbursed.paise, rates: $0.rates.map { [$0.from.stored, $0.hundredths] }, emi: $0.emi.paise, emiDay: $0.emiDay,
                    firstEMI: $0.firstEMI?.stored, bankMonths: $0.bankMonths, bankMonthsOn: $0.bankMonthsOn?.stored,
                    checkpointID: $0.interestAnswer?.checkpointID, hasInterest: $0.interestAnswer?.isIncluded,
                    history: $0.history.isEmpty ? nil : $0.history.map { LoanLineRow(day: $0.day.stored, kind: $0.kind.rawValue, amount: $0.amount.paise, isWorkedOut: $0.isWorkedOut ? true : nil) })
        }
        budgets = backup.budgets.map { BudgetRow(categoryID: $0.categoryID, month: $0.from.stored, amount: $0.amount.paise) }
        noSpendDays = backup.noSpendDays.map(\.stored)
        rewards = backup.rewards.map { RewardRow(days: $0.days, streakStart: $0.streakStart.stored) }
    }
}

private extension MoneyState {
    init(_ file: BackupFile) throws {
        self.init()
        accounts = try file.accounts.map {
            Account(id: $0.id, name: $0.name, group: $0.group, owner: $0.owner, isHidden: $0.isHidden, isOffHome: $0.isOffHome ?? false, creditLimit: try money($0.creditLimit), limitGroupID: $0.limitGroupID,
                    billDays: try billDays($0.statementDay, $0.dueDay, since: $0.billsSince))
        }
        groups = try file.limitGroups.map { LimitGroup(id: $0.id, name: $0.name, limit: try money($0.limit)) }
        for row in file.checkpoints {
            guard let target = Checkpoint.Target(kind: row.kind, id: row.targetID) else { throw BackupError.damaged }
            checkpoints.append(Checkpoint(id: row.id, target: target, day: try day(row.day), at: row.at, amount: try money(row.amount)))
            corrections[row.id] = try row.correction.map(money)
        }
        entries = try file.entries.map { row in
            LedgerEntry(id: row.id, kind: row.kind, day: try day(row.day), createdAt: row.createdAt, amount: try money(row.amount), fee: try money(row.fee),
                        original: try original(row.originalAmount, row.originalCurrency),
                        accountID: row.accountID, toAccountID: row.toAccountID, categoryID: row.categoryID, note: row.note, details: row.details,
                        photoIDs: row.photoIDs ?? [], fromChoice: row.fromCheckpointID.map { InclusionChoice(checkpointID: $0, isIncluded: row.isInFromFigure) },
                        toChoice: row.toCheckpointID.map { InclusionChoice(checkpointID: $0, isIncluded: row.isInToFigure) },
                        emi: row.emiPlanID.map { EMILink(planID: $0, number: row.emiNumber) }, repeatID: row.repeatID, isImported: row.isImported)
        }
        categories = file.categories.map {
            MoneyCategory(id: $0.id, name: $0.name, emoji: $0.emoji, kind: $0.kind, parentID: $0.parentID, breaksStreak: $0.breaksStreak)
        }
        plans = try (file.emiPlans ?? []).map { row in
            guard (1...EMIPlan.maxCount).contains(row.count) else { throw BackupError.damaged }
            var plan = EMIPlan(id: row.id, cardID: row.cardID, purchasePrice: try money(row.price), instalmentAmount: try money(row.instalment), count: row.count,
                           firstDay: try day(row.firstDay), purchaseDay: try day(row.purchaseDay), createdAt: row.createdAt, categoryID: row.categoryID,
                           note: row.note, details: row.details, photoIDs: row.photoIDs ?? [], choice: row.checkpointID.map { InclusionChoice(checkpointID: $0, isIncluded: row.isInFigure) },
                           isImported: row.isImported)
            plan.skipped = Set(row.skipped ?? [])
            return plan
        }
        billAnswers = try (file.bills ?? []).map {
            BillAnswer(cardID: $0.cardID, month: try month($0.month), amount: try $0.amount.map(money), dueDay: try $0.dueDay.map(day), isPaid: $0.isPaid)
        }
        repeats = try (file.repeats ?? []).map {
            RepeatRule(id: $0.id, createdAt: $0.createdAt, entry: try template($0.entry), frequency: $0.frequency, start: try day($0.start), doneThrough: try day($0.doneThrough),
                       subscription: try subscription($0), last: try $0.last.map(day))
        }
        stars = try (file.stars ?? []).map { Star(id: $0.id, addedAt: $0.addedAt, entry: try template($0.entry)) }
        pastSubscriptions = try (file.pastSubscriptions ?? []).map {
            PastSubscription(id: $0.id, name: $0.name, since: try day($0.since), cancelled: try $0.cancelled.map(day), paidUntil: try $0.paidUntil.map(day), price: try money($0.price),
                             renewalPrice: try $0.renewalPrice.map(money), frequency: $0.frequency, email: $0.email ?? "", notes: $0.notes ?? "",
                             accountID: $0.accountID, categoryID: $0.categoryID)
        }
        loans = try (file.loans ?? []).map(loan)
        budgets = try file.budgets.map { Budget($0.categoryID, from: try month($0.month), amount: try money($0.amount)) }
        noSpendDays = try file.noSpendDays.map(day)
        rewards = try file.rewards.map { Reward(days: $0.days, streakStart: try day($0.streakStart)) }

        for ids in [accounts.map(\.id), groups.map(\.id), checkpoints.map(\.id), entries.map(\.id) + plans.map(\.id), categories.map(\.id), billAnswers.map(\.id),
                    repeats.map(\.id) + pastSubscriptions.map(\.id), stars.map(\.id), loans.map(\.id)] {
            guard Set(ids).count == ids.count else { throw BackupError.damaged }
        }
        let known = Set(accounts.map(\.id))
        guard entries.allSatisfy({ known.contains($0.accountID) && ($0.toAccountID.map(known.contains) ?? true) }),
              plans.allSatisfy({ known.contains($0.cardID) }), billAnswers.allSatisfy({ known.contains($0.cardID) }),
              repeats.allSatisfy({ known.contains($0.entry.accountID) && ($0.entry.toAccountID.map(known.contains) ?? true) }),
              loans.allSatisfy({ loan in accounts.contains { $0.id == loan.id && $0.group == .loan } }),
              pastSubscriptions.allSatisfy({ $0.accountID.map(known.contains) ?? true }) else { throw BackupError.damaged }
    }
}

private func original(_ thousandths: Int64?, _ code: String?) throws -> ForeignAmount? {
    guard thousandths != nil || code != nil else { return nil }
    guard let thousandths, let code, let original = ForeignAmount(thousandths: thousandths, code: code) else { throw BackupError.damaged }
    return original
}

/// Ten times more than the app lets anyone type. Larger ones could make adding up crash each time the app opens.
private func money(_ paise: Int64) throws -> Money {
    guard paise.magnitude <= 10_000_000_000_000_000 else { throw BackupError.damaged }
    return Money(paise: paise)
}

private func template(_ row: BackupFile.TemplateRow) throws -> EntryTemplate {
    EntryTemplate(kind: row.kind, amount: try money(row.amount), fee: try money(row.fee), accountID: row.accountID, toAccountID: row.toAccountID, categoryID: row.categoryID,
                  note: row.note, details: row.details)
}

private func loan(_ row: BackupFile.LoanRow) throws -> Loan {
    let rates = try row.rates.map { rate in
        guard rate.count == 2 else { throw BackupError.damaged }
        return LoanRate(from: try day(rate[0]), hundredths: rate[1])
    }
    let history = try (row.history ?? []).map { line in
        guard let kind = LoanLine.Kind(rawValue: line.kind) else { throw BackupError.damaged }
        return LoanLine(day: try day(line.day), kind: kind, amount: try money(line.amount), isWorkedOut: line.isWorkedOut ?? false)
    }
    let loan = Loan(id: row.id, sanctioned: try row.sanctioned.map(money), disbursed: try money(row.disbursed), rates: rates, emi: try money(row.emi), emiDay: row.emiDay,
                    firstEMI: try row.firstEMI.map(day), bankMonths: row.bankMonths, bankMonthsOn: try row.bankMonthsOn.map(day),
                    interestAnswer: row.checkpointID.map { InclusionChoice(checkpointID: $0, isIncluded: row.hasInterest ?? false) }, history: history)
    guard (try? loan.checked()) == loan else { throw BackupError.damaged }
    return loan
}

private func subscription(_ row: BackupFile.RepeatRow) throws -> Subscription? {
    guard row.since != nil || row.fullPrice != nil || row.fullPriceFrom != nil || row.email != nil || row.notes != nil else { return nil }
    guard let since = row.since, (row.fullPrice == nil) == (row.fullPriceFrom == nil) else { throw BackupError.damaged }
    var subscription = Subscription(since: try day(since), email: row.email ?? "", notes: row.notes ?? "")
    if let price = row.fullPrice, let from = row.fullPriceFrom { subscription.discount = Subscription.Discount(fullPrice: try money(price), from: try day(from)) }
    return subscription
}

private extension String {
    /// Left out of the file when there is nothing in it.
    var nonEmpty: String? { isEmpty ? nil : self }
}

private func billDays(_ statement: Int?, _ due: Int?, since: Int?) throws -> BillDays? {
    if statement == nil, due == nil, since == nil { return nil }
    guard let statement, let due, let since, 1...31 ~= statement, 1...31 ~= due else { throw BackupError.damaged }
    return BillDays(statement: statement, due: due, since: try day(since))
}

private func month(_ stored: Int) throws -> Month {
    let month = Month(stored: stored)
    guard (1...9999).contains(month.year), (1...12).contains(month.month) else { throw BackupError.damaged }
    return month
}

private func day(_ stored: Int) throws -> Day {
    let day = Day(stored: stored)
    guard (1...(try month(stored / 100)).dayCount).contains(day.day) else { throw BackupError.damaged }
    return day
}

// MARK: - Folder

/// A folder that gets one backup file a day. The oldest ones make room.
public struct BackupFolder: Sendable {
    static let kept = 30
    let url: URL
    var disk = Disk()

    public init(url: URL) { self.url = url }

    init(url: URL, disk: Disk) { (self.url, self.disk) = (url, disk) }

    /// The date comes first, because the Files app cuts long names in the middle.
    public static func fileName(_ day: Day, copy: Int = 1) -> String {
        "\(day.isoText) MyMoney\(copy == 1 ? "" : " (\(copy))").\(Backup.fileExtension)"
    }

    /// Writes the file of `day` and returns its name. Only takes the place of `last`, the one written before by this app.
    /// Any other file of that day may hold more than this one, so it stays.
    public func save(_ data: Data, on day: Day, replacing last: String?) throws -> String {
        let taken = Set(try FileManager.default.contentsOfDirectory(atPath: url.path))
        let names = (1...).lazy.map { Self.fileName(day, copy: $0) }
        let name = names.prefix(taken.count + 1).first { $0 == last } ?? names.first { !taken.contains($0) }!
        let file = url.appending(path: name), before = taken.contains(name) ? try? disk.read(file) : nil
        try disk.write(data, file)
        // `data` was read as a backup already, so the same bytes in the folder can be restored.
        guard (try? disk.read(file)) == data else {
            if let before { try? disk.write(before, file) } else { try? FileManager.default.removeItem(at: file) }
            throw BackupError.notSaved
        }
        // The backup is safe by now, so failing to clean up isn't worth a warning.
        for old in taken.union([name]).compactMap(Self.age).sorted(by: >).dropFirst(Self.kept) {
            try? FileManager.default.removeItem(at: url.appending(path: Self.fileName(old.day, copy: old.copy)))
        }
        return name
    }

    private struct Age: Comparable {
        let day: Day, copy: Int
        static func < (a: Age, b: Age) -> Bool { (a.day, a.copy) < (b.day, b.copy) }
    }

    /// Nil for a file this app didn't name.
    private static func age(_ name: String) -> Age? {
        guard let match = name.wholeMatch(of: /(\d{4})-(\d\d)-(\d\d) MyMoney(?: \((\d+)\))?\.mymoneybackup/),
              let year = Int(match.1), let month = Int(match.2), let day = Int(match.3) else { return nil }
        let age = Age(day: Day(year, month, day), copy: match.4.flatMap { Int($0) } ?? 1)
        return fileName(age.day, copy: age.copy) == name ? age : nil
    }
}
