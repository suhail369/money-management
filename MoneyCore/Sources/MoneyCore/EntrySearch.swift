import Foundation

/// What the user looks for: words, filters or both.
public struct EntryQuery: Hashable, Sendable {
    public var text: String
    /// Nil for any date.
    public var period: Period?
    public var accountIDs: Set<UUID>
    /// A main category stands for its sub-categories too.
    public var categoryIDs: Set<UUID>
    /// Also entries without a category.
    public var includesNoCategory: Bool
    /// Nil for all.
    public var kind: EntryKind?

    public init(text: String = "", period: Period? = nil, accountIDs: Set<UUID> = [], categoryIDs: Set<UUID> = [], includesNoCategory: Bool = false,
                kind: EntryKind? = nil) {
        self.text = text
        self.period = period
        self.accountIDs = accountIDs
        self.categoryIDs = categoryIDs
        self.includesNoCategory = includesNoCategory
        self.kind = kind
    }

    /// Nothing to look for yet.
    public var isEmpty: Bool { !hasFilters && words.isEmpty }

    public var hasFilters: Bool { period != nil || !accountIDs.isEmpty || !categoryIDs.isEmpty || includesNoCategory || kind != nil }

    /// Keeps the words.
    public mutating func clearFilters() { self = EntryQuery(text: text) }

    public func includes(_ category: MoneyCategory) -> Bool {
        categoryIDs.contains(category.id) || category.parentID.map(categoryIDs.contains) ?? false
    }

    /// Choosing a main category takes the place of its sub-categories. Choosing one of those narrows it to that one.
    public mutating func toggle(_ category: MoneyCategory, in tree: CategoryTree) {
        if categoryIDs.remove(category.id) != nil { return }
        if let parentID = category.parentID { categoryIDs.remove(parentID) }
        categoryIDs.subtract(tree.subcategories(of: category.id).map(\.id))
        categoryIDs.insert(category.id)
    }

    /// The parts of a note with something that was typed, in order.
    public func matches(in note: String) -> [Range<String.Index>] {
        let words = words
        guard !words.isEmpty else { return [] }
        let folded = Folded(note)
        return words.flatMap { folded.matches(of: $0.letters) }.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { result, range in
            if let last = result.last, last.upperBound >= range.lowerBound {
                result[result.count - 1] = last.lowerBound..<Swift.max(last.upperBound, range.upperBound)
            } else {
                result.append(range)
            }
        }
    }

    // MARK: Words

    struct Word {
        let letters: [Unicode.Scalar]
        /// When it is a number: every amount that begins like it, in paise.
        let amounts: ClosedRange<Int64>?
        /// What is in front of that number, such as `us$`. Empty for rupees or when there is nothing.
        let currency: String
    }

    /// Commas and such after a word don't belong to it.
    var words: [Word] {
        text.split(whereSeparator: \.isWhitespace).compactMap { part in
            var part = part
            while let last = part.last, ",;.".contains(last) { part.removeLast() }
            let letters = Folded.plain(String(part))
            let sign = part.prefix { !("0"..."9").contains($0) }
            return letters.isEmpty ? nil : Word(letters: letters, amounts: Self.amounts(part.dropFirst(sign.count)), currency: sign == "₹" ? "" : sign.lowercased())
        }
    }

    /// `720` is any amount from ₹720 to ₹720.99, and `720.5` from ₹720.50 to ₹720.59.
    private static func amounts(_ typed: Substring) -> ClosedRange<Int64>? {
        let parts = typed.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let isDigit = { (c: Character) in ("0"..."9").contains(c) }
        guard let whole = parts.first, whole.first.map(isDigit) == true, whole.allSatisfy({ isDigit($0) || $0 == "," }),
              let rupees = Int64(whole.filter(isDigit)), rupees < Int64.max / 100 - 1 else { return nil }
        let paise = parts.count > 1 ? parts[1] : ""
        guard paise.count <= 2, paise.allSatisfy(isDigit) else { return nil }
        let step: Int64 = [100, 10, 1][paise.count], start = rupees * 100 + (Int64(paise) ?? 0) * step
        return start...start + step - 1
    }
}

/// What was found, and what it adds up to.
public struct EntryResults: Sendable {
    public struct MonthGroup: Identifiable, Hashable, Sendable {
        public let month: Month
        public let days: [DayEntries]
        public let spent: Money
        public let received: Money
        public var id: Month { month }
    }

    /// Newest first.
    public let entries: [LedgerEntry]
    public let months: [MonthGroup]
    public let spent: Money
    public let received: Money
    /// Transfers between accounts, which are neither spending nor income.
    public let moved: Money
    /// Some of what was found is on a family account, which isn't in the totals.
    public let leavesOutFamily: Bool

    init(_ entries: [LedgerEntry], counts: (LedgerEntry) -> Bool) {
        self.entries = entries
        months = DayEntries.list(entries, counts: counts).chunked(by: \.day.inMonth).map { month, days in
            MonthGroup(month: month, days: days, spent: days.map(\.spent).sum(), received: days.map(\.received).sum())
        }
        spent = months.map(\.spent).sum()
        received = months.map(\.received).sum()
        let counted = entries.filter(counts)
        moved = counted.filter { $0.kind == .transfer }.map(\.amount).sum()
        leavesOutFamily = counted.count < entries.count
    }

    /// The newer one of two with the same amount comes first.
    public var biggestFirst: [LedgerEntry] { entries.enumerated().sorted { ($0.element.amount, $1.offset) > ($1.element.amount, $0.offset) }.map(\.element) }
}

/// Every entry, ready to be searched. The slow part is done once, so results can follow each letter that is typed.
public struct EntrySearch: Sendable {
    private struct Line: Sendable {
        let entry: LedgerEntry
        /// Everything that is searched, as plain letters. Each part is on its own line, so a word can't match across two.
        let text: [UInt8]
        /// How an amount in another currency can begin.
        let signs: [String]
        let category: MoneyCategory?
        let isFamily: Bool
    }

    private let lines: [Line]
    private let familyIDs: Set<UUID>

    public init(ledger: Ledger, categories: CategoryTree) {
        familyIDs = Set(ledger.accounts.filter { $0.owner == .family }.map(\.id))
        // Looked up once for each currency, because that is slow.
        let currencies = Dictionary(uniqueKeysWithValues: ledger.usedCurrencies.map { code in
            (code, (letters: Self.letters("\n\(code)\n\(Currencies.named(code).name)"), signs: [code.lowercased(), Currencies.sign(of: code).lowercased()]))
        })
        lines = ledger.activity.newestFirst.map { entry in
            let currency = entry.original.flatMap { currencies[$0.code] }
            return Line(entry: entry, text: Self.letters(of: EntryTemplate(entry), ledger, categories) + (currency?.letters ?? []), signs: currency?.signs ?? [], category: entry.categoryID.flatMap { categories[$0] },
                 isFamily: ledger.owner(of: entry) == .family)
        }
    }

    public func results(for query: EntryQuery) -> EntryResults {
        let words = Self.words(query)
        guard !words.isEmpty || query.hasFilters else { return EntryResults([]) { _ in true } }
        let found = lines.filter { line in
            fits(line, query) && words.allSatisfy { Self.has($0, line.text, line.entry.amount) || isOriginal(of: line, $0) }
        }
        // The user asked for a family account, so what is on it counts.
        let countsFamily = !query.accountIDs.isDisjoint(with: familyIDs)
        let left = countsFamily ? [] : Set(found.filter(\.isFamily).map(\.entry.id))
        return EntryResults(found.map(\.entry)) { !left.contains($0.id) }
    }

    /// The amount in another currency, with or without its sign or code.
    private func isOriginal(of line: Line, _ word: Word) -> Bool {
        guard let original = line.entry.original, let amounts = word.amounts else { return false }
        return amounts.contains(original.thousandths / 10) && (word.currency.isEmpty || line.signs.contains(word.currency))
    }

    private func fits(_ line: Line, _ query: EntryQuery) -> Bool {
        let entry = line.entry
        if let period = query.period, !period.contains(entry.day) { return false }
        if let kind = query.kind, entry.kind != kind { return false }
        if !query.accountIDs.isEmpty, !query.accountIDs.contains(entry.accountID), !(entry.toAccountID.map(query.accountIDs.contains) ?? false) { return false }
        guard !query.categoryIDs.isEmpty || query.includesNoCategory else { return true }
        return line.category.map(query.includes) ?? (query.includesNoCategory && entry.kind != .transfer)
    }

    // MARK: Letters

    typealias Word = (letters: [UInt8], amounts: ClosedRange<Int64>?, currency: String)

    static func letters(_ text: String) -> [UInt8] { bytes(Folded.plain(text)) }

    /// Everything that is searched, with each part on its own line.
    static func letters(of entry: EntryTemplate, _ ledger: Ledger, _ categories: CategoryTree) -> [UInt8] {
        let category = entry.categoryID.flatMap { categories[$0] }
        let accounts = [entry.accountID, entry.toAccountID].map { ledger.account($0)?.name }
        let parts = [entry.note, entry.details, category?.name, category?.parentID.flatMap { categories[$0]?.name }] + accounts
        return letters(parts.compactMap(\.self).joined(separator: "\n"))
    }

    static func words(_ query: EntryQuery) -> [Word] { query.words.map { (bytes($0.letters), $0.amounts, $0.currency) } }

    /// All words must fit, each as text or as the amount.
    static func has(_ words: [Word], _ text: [UInt8], _ amount: Money?) -> Bool {
        words.allSatisfy { has($0, text, amount) }
    }

    private static func has(_ word: Word, _ text: [UInt8], _ amount: Money?) -> Bool {
        if word.currency.isEmpty, let amount, word.amounts?.contains(amount.paise) == true { return true }
        return contains(text, word.letters)
    }

    static func has(_ letters: [Unicode.Scalar], in text: [UInt8]) -> Bool { contains(text, bytes(letters)) }

    private static func bytes(_ letters: [Unicode.Scalar]) -> [UInt8] {
        var text = String.UnicodeScalarView()
        text.append(contentsOf: letters)
        return Array(String(text).utf8)
    }

    private static func contains(_ text: [UInt8], _ word: [UInt8]) -> Bool {
        text.withUnsafeBytes { text in word.withUnsafeBytes { word in memmem(text.baseAddress!, text.count, word.baseAddress!, word.count) != nil } }
    }
}
