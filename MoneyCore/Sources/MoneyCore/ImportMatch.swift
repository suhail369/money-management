import Foundation

/// What an import adds and removes. Everything else in the app stays as it is.
public struct ImportChanges: Equatable, Sendable {
    public internal(set) var accounts: [Account] = []
    /// A main category comes before what is inside it.
    public internal(set) var categories: [MoneyCategory] = []
    public internal(set) var entries: [LedgerEntry] = []
    public internal(set) var plans: [EMIPlan] = []
    /// Earlier imported entries and EMIs that Money Manager no longer has.
    public internal(set) var removed: Set<UUID> = []

    // Counted in rows of the file, where every instalment is one.
    public internal(set) var added = 0
    public internal(set) var unchanged = 0
    public internal(set) var gone = 0

    public var isEmpty: Bool { added == 0 && gone == 0 }
}

/// Fits a Money Manager file to what is already in the app.
///
/// Every row has a fixed ID, so importing a newer file only adds what is new. What was changed in the app stays as it was changed there.
public struct ImportMatch: Equatable, Sendable {
    public enum Place: Hashable, Sendable {
        case existing(UUID)
        case new(AccountGroup, Owner)
    }

    /// An account as Money Manager had it, and where its entries go.
    public struct OldAccount: Identifiable, Hashable, Sendable {
        public let name: String
        public let entries: Int
        public let lastDay: Day
        public var place: Place
        public var id: String { name }
    }

    /// The ones used most come first.
    public var accounts: [OldAccount]
    public let file: MoneyManagerFile

    private struct OldCategory: Hashable { let kind: CategoryKind, main, sub: String }

    /// Instalments that make up one whole EMI, by their place in `file.rows`.
    private let emis: [[Int]]
    /// Where earlier imports put each category, also when it was renamed since.
    private let knownCategories: [OldCategory: UUID]

    public init(file: MoneyManagerFile, ledger: Ledger, categories: CategoryTree) {
        self.file = file
        emis = Self.emis(in: file.rows)

        let entries = Dictionary((ledger.entries + ledger.plans.map(\.purchase)).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var ids = file.rows.map(\.id)
        for emi in emis {
            let planID = Self.planID(file.rows[emi[0]])
            if entries[planID] != nil { for index in emi { ids[index] = planID } }
        }
        var accountVotes: [String: [UUID: Int]] = [:], categoryVotes: [OldCategory: [UUID: Int]] = [:]
        for (row, id) in zip(file.rows, ids) {
            guard let entry = entries[id] else { continue }
            accountVotes[row.account, default: [:]][entry.accountID, default: 0] += 1
            if let categoryID = entry.categoryID, categories[categoryID]?.kind == row.kind.categoryKind {
                categoryVotes[Self.category(of: row), default: [:]][categoryID, default: 0] += 1
            }
        }
        // Moving a single entry somewhere else doesn't move the others.
        func winner(_ votes: [UUID: Int]) -> UUID? { votes.max { ($0.value, $0.key.uuidString) < ($1.value, $1.key.uuidString) }?.key }
        knownCategories = categoryVotes.compactMapValues(winner)

        accounts = Self.byUse(file.rows.indices.map { $0 }) { file.rows[$0].account }.map { name, rows in
            let known = accountVotes[name].flatMap(winner) ?? ledger.accounts.first { $0.name.isSameName(as: name) }?.id
            return OldAccount(name: name, entries: rows.count, lastDay: rows.map { file.rows[$0].day }.max()!,
                              place: known.map(Place.existing) ?? .new(.guess(from: name), .mine))
        }
    }

    /// Groups with the biggest first. Groups of the same size keep their order in the file.
    private static func byUse<Key: Hashable>(_ rows: [Int], _ key: (Int) -> Key) -> [(key: Key, rows: [Int])] {
        Dictionary(grouping: rows, by: key).map { (key: $0.key, rows: $0.value) }.sorted { ($1.rows.count, $0.rows[0]) < ($0.rows.count, $1.rows[0]) }
    }

    private static func category(of row: MoneyManagerFile.Row) -> OldCategory {
        OldCategory(kind: row.kind.categoryKind ?? .expense, main: row.category, sub: row.subcategory)
    }

    // MARK: EMI

    /// One instalment, such as `Fridge (5/6)`.
    private struct Part: Hashable {
        let note, account, category, subcategory: String
        let number, count: Int
        let day: Day

        init?(_ row: MoneyManagerFile.Row) {
            guard row.kind == .expense, let match = row.note.firstMatch(of: /\((\d{1,3})\/(\d{1,3})\)$/), let number = Int(match.1), let count = Int(match.2),
                  (2...EMIPlan.maxCount).contains(count), (1...count).contains(number) else { return nil }
            (note, account, category, subcategory) = (NoteIndex.clean(row.note), row.account, row.category, row.subcategory)
            (self.number, self.count, day) = (number, count, row.day)
        }

        private init(_ part: Part, number: Int, day: Day) {
            (note, account, category, subcategory, count) = (part.note, part.account, part.category, part.subcategory, part.count)
            (self.number, self.day) = (number, day)
        }

        /// The first instalment is on `day`, and the others follow a month apart.
        func later(_ number: Int) -> Part { Part(self, number: number, day: day.adding(months: number - 1)) }
    }

    private static func planID(_ first: MoneyManagerFile.Row) -> UUID { UUID(hashing: "EMI \(first.id.uuidString)") }

    /// Only an EMI with all its instalments, a month apart and equally high, can become a plan without changing what past months cost.
    private static func emis(in rows: [MoneyManagerFile.Row]) -> [[Int]] {
        let parts = rows.map(Part.init)
        var waiting: [Part: [Int]] = [:]
        for (index, part) in parts.enumerated() { if let part { waiting[part, default: []].append(index) } }
        var found: [[Int]] = []
        for (index, part) in parts.enumerated() {
            guard let part, part.number == 1 else { continue }
            let later = (2...part.count).compactMap { waiting[part.later($0)]?.first }
            let amounts = ([index] + later).map { rows[$0].amount }
            // The first or last one often takes the paise left over.
            guard later.count == part.count - 1, let least = amounts.min(), let most = amounts.max(), least > .zero, most - least < Money(rupees: 1) else { continue }
            for number in 2...part.count { waiting[part.later(number)]?.removeFirst() }
            found.append([index] + later)
        }
        return found
    }

    private func plan(_ emi: [Int], cardID: UUID, categoryID: UUID?, today: Day) -> EMIPlan {
        let rows = emi.map { file.rows[$0] }, first = rows[0], isBought = first.day <= today
        let amounts = Dictionary(grouping: rows.map(\.amount)) { $0 }
        let usual = amounts.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }!.key
        // Money Manager doesn't know when it was bought or what it cost, so there is no interest.
        let purchaseDay = isBought ? first.day : min(today, first.day.adding(months: -1))
        return EMIPlan(id: Self.planID(first), cardID: cardID, purchasePrice: max(rows.map(\.amount).sum(), usual * rows.count), instalmentAmount: usual,
                       count: rows.count, firstDay: first.day, purchaseDay: purchaseDay, createdAt: isBought ? first.at : purchaseDay.date(),
                       categoryID: categoryID, note: NoteIndex.clean(first.note), details: rows.map(\.detailsWithOriginal).first { !$0.isEmpty } ?? "", isImported: true)
    }

    // MARK: Changes

    /// What importing with the chosen accounts does. `ledger` and `categories` are the ones this was made with.
    /// New accounts and categories get their IDs from `newID`. Everything else has a fixed one.
    public func changes(to ledger: Ledger, categories: CategoryTree, today: Day, newID: () -> UUID = { UUID() }) -> ImportChanges {
        var result = ImportChanges()
        let rows = file.rows, places = Dictionary(accounts.map { ($0.name, $0.place) }, uniquingKeysWith: { a, _ in a })
        let known = Set(ledger.entries.map(\.id) + ledger.plans.map(\.id))
        var kept = Set<UUID>()

        // Entries first, to know which accounts and categories are needed at all.
        var newEMIs: [[Int]] = [], single = Set(rows.indices)
        for emi in emis {
            let planID = Self.planID(rows[emi[0]])
            if known.contains(planID) {
                kept.insert(planID)
                result.unchanged += emi.count
            } else if isCard(places[rows[emi[0]].account], in: ledger) {
                newEMIs.append(emi)
            } else {
                continue
            }
            single.subtract(emi)
        }
        let running = Self.instalments(of: ledger.plans)
        // Money Manager may have added the same repeating entry. Each one here stands for one row.
        var repeated = Dictionary(ledger.entries.filter { $0.repeatID != nil }.map { (RepeatKey($0), 1) }, uniquingKeysWith: +)
        let newRows = single.sorted().filter { index in
            let row = rows[index]
            if known.contains(row.id) {
                kept.insert(row.id)
            } else if case .existing(let accountID) = places[row.account], let part = Part(row), let planID = running[Self.key(part, cardID: accountID)] {
                // A file with only a later period has a part of an EMI that is already here.
                kept.insert(planID)
            } else if case .existing(let accountID) = places[row.account], let left = repeated[RepeatKey(row, accountID: accountID)], left > 0 {
                repeated[RepeatKey(row, accountID: accountID)] = left - 1
            } else {
                return true
            }
            result.unchanged += 1
            return false
        }
        let used = newRows + newEMIs.joined()
        result.added = used.count

        let accountIDs = addAccounts(for: Set(used.map { rows[$0].account }), ledger: ledger, newID, to: &result)
        let categoryIDs = addCategories(for: used.sorted(), categories: categories, newID, to: &result)

        for index in newRows {
            let row = rows[index]
            result.entries.append(LedgerEntry(id: row.id, kind: row.kind, day: row.day, createdAt: row.at, amount: row.amount, original: row.original,
                                              accountID: accountIDs[row.account]!,
                                              categoryID: categoryIDs[Self.category(of: row)], note: row.note, details: row.details, isImported: true))
        }
        for emi in newEMIs {
            let first = rows[emi[0]], plan = plan(emi, cardID: accountIDs[first.account]!, categoryID: categoryIDs[Self.category(of: first)], today: today)
            result.plans.append(plan)
            // The app adds the others when they are due.
            for (offset, index) in emi.enumerated() where rows[index].day <= today {
                let row = rows[index]
                result.entries.append(LedgerEntry(id: plan.entryID(offset + 1), kind: .expense, day: row.day, createdAt: row.at, amount: row.amount, accountID: plan.cardID,
                                                  categoryID: plan.categoryID, note: plan.note, details: row.detailsWithOriginal, emi: EMILink(planID: plan.id, number: offset + 1),
                                                  isImported: true))
            }
        }
        remove(from: ledger, keeping: kept, in: &result)
        return result
    }

    /// Takes out what Money Manager no longer has. Outside the period of the file, nothing is known about it.
    private func remove(from ledger: Ledger, keeping kept: Set<UUID>, in result: inout ImportChanges) {
        let period = file.firstDay...file.lastDay
        for plan in ledger.plans where plan.isImported && !kept.contains(plan.id) && period.contains(plan.firstDay) {
            result.removed.formUnion([plan.id] + ledger.entries.filter { $0.emi?.planID == plan.id }.map(\.id))
            result.gone += plan.count
        }
        for entry in ledger.entries where entry.isImported && entry.emi == nil && !kept.contains(entry.id) && period.contains(entry.day) {
            result.removed.insert(entry.id)
            result.gone += 1
        }
    }

    private struct RepeatKey: Hashable {
        let kind: EntryKind, day: Day, accountID: UUID, amount: Money

        init(_ entry: LedgerEntry) { (kind, day, accountID, amount) = (entry.kind, entry.day, entry.accountID, entry.amount) }
        init(_ row: MoneyManagerFile.Row, accountID: UUID) { (kind, day, self.accountID, amount) = (row.kind, row.day, accountID, row.amount) }
    }

    private struct InstalmentKey: Hashable { let cardID: UUID, note: String, number, count: Int, day: Day }

    private static func key(_ part: Part, cardID: UUID) -> InstalmentKey {
        InstalmentKey(cardID: cardID, note: part.note.lowercased(), number: part.number, count: part.count, day: part.day)
    }

    private static func instalments(of plans: [EMIPlan]) -> [InstalmentKey: UUID] {
        Dictionary(plans.flatMap { plan in
            plan.instalments.map { (InstalmentKey(cardID: plan.cardID, note: plan.note.lowercased(), number: $0.number, count: plan.count, day: $0.day), plan.id) }
        }, uniquingKeysWith: { a, _ in a })
    }

    private func isCard(_ place: Place?, in ledger: Ledger) -> Bool {
        switch place {
        case .existing(let id): ledger.account(id)?.group == .creditCard
        case .new(let group, _): group == .creditCard
        case nil: false
        }
    }

    private func addAccounts(for names: Set<String>, ledger: Ledger, _ newID: () -> UUID, to result: inout ImportChanges) -> [String: UUID] {
        var ids: [String: UUID] = [:]
        for account in accounts where names.contains(account.name) {
            switch account.place {
            case .existing(let id): ids[account.name] = id
            case .new(let group, let owner):
                let taken = (ledger.accounts + result.accounts).map(\.name)
                let free = (1...).lazy.map { $0 == 1 ? account.name : "\(account.name) \($0)" }.first { name in !taken.contains { $0.isSameName(as: name) } }!
                let new = Account(id: newID(), name: free, group: group, owner: owner)
                result.accounts.append(new)
                ids[account.name] = new.id
            }
        }
        return ids
    }

    private func addCategories(for used: [Int], categories: CategoryTree, _ newID: () -> UUID, to result: inout ImportChanges) -> [OldCategory: UUID] {
        var ids: [OldCategory: UUID] = [:], added: [MoneyCategory] = []
        func find(_ old: OldCategory, name: String, parentID: UUID?) -> UUID? {
            knownCategories[old] ?? (categories.all + added).first { $0.kind == old.kind && $0.parentID == parentID && $0.name.isSameName(as: name) }?.id
        }
        func add(_ name: (emoji: String, name: String), _ kind: CategoryKind, inside parent: MoneyCategory?) -> UUID {
            let new = MoneyCategory(id: newID(), name: name.name, emoji: name.emoji, kind: kind, parentID: parent?.id, breaksStreak: StreakDefault.breaksStreak(name.name, inside: parent))
            added.append(new)
            return new.id
        }
        for kind in CategoryKind.allCases {
            let rows = used.filter { file.rows[$0].kind.categoryKind == kind && !file.rows[$0].category.isEmpty }
            for (main, rows) in Self.byUse(rows, { file.rows[$0].category }) {
                let old = OldCategory(kind: kind, main: main, sub: ""), name = Self.name(main)
                // When only sub-categories were used before, one of them leads to the main one.
                let sibling = knownCategories.filter { $0.key.kind == kind && $0.key.main == main }.min { $0.key.sub < $1.key.sub }.flatMap { categories[$0.value]?.parentID }
                let mainID = find(old, name: name.name, parentID: nil) ?? sibling ?? add(name, kind, inside: nil)
                ids[old] = mainID
                let tree = CategoryTree(categories.all + added), found = tree[mainID], parent = found?.parentID.flatMap { tree[$0] } ?? found
                for (sub, _) in Self.byUse(rows.filter { !file.rows[$0].subcategory.isEmpty }, { file.rows[$0].subcategory }) {
                    let old = OldCategory(kind: kind, main: main, sub: sub), name = Self.name(sub)
                    ids[old] = find(old, name: name.name, parentID: parent?.id) ?? add(name, kind, inside: parent)
                }
            }
        }
        result.categories = added
        return ids
    }

    /// Money Manager keeps the emoji in the name. A name of only an emoji stays a name.
    private static func name(_ text: String) -> (emoji: String, name: String) {
        let parts = Emoji.split(text)
        return parts.name.isEmpty ? ("", text) : parts
    }
}

private extension String {
    func isSameName(as other: String) -> Bool { caseInsensitiveCompare(other) == .orderedSame }
}

extension AccountGroup {
    /// What an account most likely is, to begin with. The user checks it.
    static func guess(from name: String) -> AccountGroup {
        let all = name.lowercased().split { !$0.isLetter }.map(String.init)
        // Also two words together, such as `google pay`.
        let words = Set(all + zip(all, all.dropFirst()).map { "\($0) \($1)" })
        let hints: [(AccountGroup, Set<String>)] = [
            (.debitCard, ["debit"]), (.creditCard, ["cc", "credit", "card", "amex", "visa", "mastercard", "rupay"]),
            (.prepaid, ["wallet", "upi", "paytm", "phonepe", "gpay", "google pay", "amazon pay", "prepaid"]), (.cash, ["cash"]), (.loan, ["loan"]), (.insurance, ["insurance"]),
            (.investment, ["fund", "funds", "stocks", "shares", "investment", "investments", "demat"]), (.savings, ["savings"]),
        ]
        return hints.first { !$0.1.isDisjoint(with: words) }?.0 ?? .bank
    }
}
