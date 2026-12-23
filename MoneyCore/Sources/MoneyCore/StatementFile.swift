import Foundation

/// Which column of a statement holds what, counted from 0.
public struct StatementColumns: Hashable, Codable, Sendable {
    public var date, text: Int?
    /// Money out and in, when they have their own columns.
    public var out, `in`: Int?
    /// One column for both.
    public var amount: Int?
    /// Says debit or credit for `amount`.
    public var sign: Int?
    public var balance: Int?
    var balanceSign: Int?
    /// What an amount means that doesn't say so itself. Nil when only the user knows.
    public var plainIsOut: Bool?

    public init() {}

    public var isClear: Bool { date != nil && (out != nil || self.in != nil || (amount != nil && plainIsOut != nil)) }
}

/// The payments on a statement, oldest first.
public struct Statement: Sendable {
    public struct Row: Identifiable, Hashable, Sendable {
        /// Its number in the file.
        public let id: Int
        public let day: Day
        /// What the bank wrote.
        public let text: String
        /// Below zero for money out.
        public let amount: Money
        let balance: Money?
    }

    public typealias Problem = MoneyManagerFile.Problem

    public let rows: [Row]
    /// Rows that can't be read.
    public let problems: [Problem]
    public let firstDay, lastDay: Day
    /// The balance after the last row.
    public let lastBalance: Money?
    /// How often the balance changes by something else than the next amount, because rows are missing.
    public let gaps: Int
}

/// A bank's or card's statement: finds the table with the payments and reads its rows.
public struct StatementFile: Sendable {
    /// What is above each column.
    public let titles: [String]
    private let rows: [StatementTable.Row]
    private let found: StatementColumns

    public init(data: Data) throws {
        let readings = try StatementTable.readings(data)
        for table in readings {
            for (index, row) in table.rows.enumerated() {
                let below = table.rows[(index + 1)...]
                guard let found = Self.columns(named: row, below: below) else { continue }
                guard below.contains(where: { Self.isPayment($0, found) }) else { continue }
                (titles, rows, self.found) = (row.cells, Array(below), found)
                return
            }
        }
        if readings.contains(where: { table in table.rows.contains { Self.columns(named: $0, below: []) != nil } }) { throw StatementError.nothingInside }

        // No title is known, so look for the first row with a date and an amount. The user says what the rest is.
        let guesses = readings.compactMap { table -> (table: StatementTable, first: Int, date: Int)? in
            for (index, row) in table.rows.enumerated() {
                if let date = row.cells.firstIndex(where: { StatementDate($0) != nil }), row.cells.indices.contains(where: { $0 != date && StatementAmount(row.cells[$0]) != nil }) {
                    return (table, index, date)
                }
            }
            return nil
        }
        guard let best = guesses.max(by: { $0.table.rows[$0.first].cells.count < $1.table.rows[$1.first].cells.count }) else { throw StatementError.noTable }
        let width = best.table.rows[best.first...].map(\.cells.count).max() ?? 0
        let above = best.table.rows[..<best.first].last { row in row.cells.contains { !$0.isEmpty } }?.cells ?? []
        titles = (0..<width).map { above.indices.contains($0) && !above[$0].isEmpty ? above[$0] : "Column \($0 + 1)" }
        rows = Array(best.table.rows[best.first...])
        var columns = StatementColumns()
        columns.date = best.date
        found = columns
    }

    /// The first rows, to see what is in each column.
    public var sample: [[String]] { rows.filter { StatementDate($0[found.date]) != nil }.prefix(4).map(\.cells) }

    // MARK: Columns

    private enum Role: Hashable { case date, balance, out, `in`, sign, amount, text }

    /// What a title stands for. Of two with the same role, the lower rank wins.
    private static func role(_ title: String) -> (role: Role, rank: Int)? {
        // "BillingAmountSign" is three words.
        let spaced = title.replacing(/([a-z])([A-Z])/) { "\($0.1) \($0.2)" }.lowercased()
        let list = spaced.split { !$0.isLetter }.map(String.init), words = Set(list)
        func has(_ any: Set<String>) -> Bool { !words.isDisjoint(with: any) }
        if has(["card", "limit", "points", "reward", "count", "ref", "reference", "chq", "cheque", "no", "number", "branch", "due"]) { return nil }
        if has(["date", "dt", "dat"]) { return (.date, has(["transaction", "txn", "tran", "trans"]) ? 0 : has(["value"]) ? 3 : has(["posting", "posted", "post"]) ? 2 : 1) }
        if has(["balance", "bal"]) { return (.balance, 0) }
        let pairs = zip(list, list.dropFirst()).map { "\($0) \($1)" }
        let isOut = has(["withdrawal", "withdrawals", "withdrawl", "debit", "debits", "debited", "dr"]) || pairs.contains { ["paid out", "money out"].contains($0) }
        let isIn = has(["deposit", "deposits", "credit", "credits", "credited", "cr"]) || pairs.contains { ["paid in", "money in"].contains($0) }
        if isOut, isIn { return (.sign, 0) }
        if isOut || isIn { return (isOut ? .out : .in, 0) }
        if has(["type", "sign", "indicator"]) { return (.sign, 1) }
        if has(["amount", "amt"]) { return has(["intl", "international", "foreign", "original"]) ? nil : (.amount, 0) }
        if has(["narration", "description", "particulars"]) { return (.text, 0) }
        if has(["remarks", "details", "merchant", "payee"]) { return (.text, 1) }
        return has(["transaction", "transactions"]) ? (.text, 2) : nil
    }

    /// Nil when this isn't a row of titles.
    private static func columns(named row: StatementTable.Row, below: ArraySlice<StatementTable.Row>) -> StatementColumns? {
        let roles = row.cells.enumerated().compactMap { index, title in role(title).map { (index: index, role: $0.role, rank: $0.rank) } }
        func best(_ role: Role) -> Int? { roles.filter { $0.role == role }.min { ($0.rank, $0.index) < ($1.rank, $1.index) }?.index }
        guard let date = best(.date) else { return nil }
        var columns = StatementColumns()
        (columns.date, columns.text, columns.balance, columns.out, columns.in, columns.amount) = (date, best(.text), best(.balance), best(.out), best(.in), best(.amount))

        // "Debit/Credit" can hold the words, or amounts for both.
        let payments = below.lazy.filter { StatementDate($0[date]) != nil }.prefix(500)
        var signs: [Int] = []
        for column in roles.filter({ $0.role == .sign }).sorted(by: { ($0.rank, $0.index) < ($1.rank, $1.index) }).map(\.index) {
            let values = payments.map { $0[column] }.filter { !$0.isEmpty }
            if values.isEmpty { continue }
            if values.allSatisfy({ StatementAmount.isOut(sign: $0) != nil }) { signs.append(column) } else if columns.amount == nil, StatementAmount(values[0]) != nil { columns.amount = column }
        }
        if let balance = columns.balance, let after = signs.first(where: { $0 == balance + 1 }), signs.count > 1 || columns.out != nil {
            columns.balanceSign = after
            signs.removeAll { $0 == after }
        }
        if columns.out != nil || columns.in != nil { columns.amount = nil } else { columns.sign = signs.first }
        return columns.out != nil || columns.in != nil || columns.amount != nil ? columns : nil
    }

    /// The columns as far as titles and amounts tell. `isDebt` is for a card or loan, whose statement counts what is owed.
    public func columns(isDebt: Bool) -> StatementColumns {
        var columns = found
        let payments = rows.filter { StatementDate($0[columns.date]) != nil }
        if columns.amount != nil {
            let amounts = payments.compactMap { StatementAmount($0[columns.amount]) }, signs = payments.compactMap { StatementAmount.isOut(sign: $0[columns.sign]) }
            let marks = Set(amounts.compactMap(\.isOut) + signs)
            if isDebt {
                columns.plainIsOut = true
            } else if marks.count == 1 {
                // Only one of the two is marked, so the others are the opposite.
                columns.plainIsOut = !marks.first!
            } else if marks.count == 2 || amounts.contains(where: \.money.isNegative) {
                columns.plainIsOut = false
            }
        }
        // The balance knows better than any title.
        guard !isDebt, columns.balance != nil else { return columns }
        var normal = columns, other = columns
        (normal.plainIsOut, other.plainIsOut) = (columns.plainIsOut ?? false, !(columns.plainIsOut ?? false))
        (other.out, other.in) = (columns.in, columns.out)
        let votes = (Self.order(entries(normal).rows).matches, Self.order(entries(other).rows).matches)
        if votes.0 != votes.1 { columns = votes.0 > votes.1 ? normal : other }
        return columns
    }

    // MARK: Rows

    private enum Reading { case nothing, unreadable, both, money(Money) }

    private static func reading(_ row: StatementTable.Row, _ columns: StatementColumns) -> Reading {
        func value(_ column: Int?) -> StatementAmount?? {
            let text = row[column]
            guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return .some(nil) }
            return StatementAmount(text).map { $0.money == .zero ? .some(nil) : .some($0) } ?? .none
        }
        if columns.out != nil || columns.in != nil {
            guard let out = value(columns.out), let `in` = value(columns.in) else { return .unreadable }
            if out != nil, `in` != nil { return .both }
            return out.map { .money(-$0.money) } ?? `in`.map { .money($0.money) } ?? .nothing
        }
        guard let amount = value(columns.amount) else { return .unreadable }
        guard let amount else { return .nothing }
        if let isOut = amount.isOut ?? StatementAmount.isOut(sign: row[columns.sign]) {
            let size = amount.money.isNegative ? -amount.money : amount.money
            return .money(isOut ? -size : size)
        }
        return .money(columns.plainIsOut == true ? -amount.money : amount.money)
    }

    private static func isPayment(_ row: StatementTable.Row, _ columns: StatementColumns) -> Bool {
        if StatementDate(row[columns.date]) != nil, case .money = reading(row, columns) { true } else { false }
    }

    /// In the order of the file.
    private func entries(_ columns: StatementColumns) -> (rows: [Statement.Row], problems: [Statement.Problem]) {
        let dates = rows.map { StatementDate($0[columns.date]) }
        let monthFirst = dates.contains { $0 != nil && $0?.day(monthFirst: false) == nil && $0?.day(monthFirst: true) != nil }
        var found: [Statement.Row] = [], problems: [Statement.Problem] = [], canContinue = false
        for (row, date) in zip(rows, dates) {
            let dateText = row[columns.date], reading = Self.reading(row, columns), text = row[columns.text]
            guard let day = date?.day(monthFirst: monthFirst) else {
                if dateText.isEmpty, canContinue, !text.isEmpty, row.cells.count(where: { !$0.isEmpty }) == 1, let last = found.popLast() {
                    // A long text goes on in the next row.
                    found.append(Statement.Row(id: last.id, day: last.day, text: "\(last.text) \(text)", amount: last.amount, balance: last.balance))
                    continue
                }
                canContinue = false
                // Totals have no date. Something that looks like a date with an amount next to it is a payment.
                if case .money = reading, dateText.contains(where: \.isNumber), StatementAmount(dateText) == nil {
                    problems.append(Statement.Problem(row: row.number, reason: "The date can't be read"))
                }
                continue
            }
            canContinue = false
            switch reading {
            case .nothing: continue
            case .unreadable: problems.append(Statement.Problem(row: row.number, reason: "The amount can't be read"))
            case .both: problems.append(Statement.Problem(row: row.number, reason: "It has both money out and money in"))
            case .money(let amount):
                let balance = StatementAmount(row[columns.balance]).map { ($0.isOut ?? StatementAmount.isOut(sign: row[columns.balanceSign])) == true ? -$0.money : $0.money }
                found.append(Statement.Row(id: row.number, day: day, text: text, amount: amount, balance: balance))
                canContinue = true
            }
        }
        return (found, problems)
    }

    /// Whether the newest row comes first, and how many balances follow from the amounts then.
    private static func order(_ rows: [Statement.Row]) -> (isNewestFirst: Bool, matches: Int, steps: Int) {
        var steps = 0, down = 0, up = 0
        for (a, b) in zip(rows, rows.dropFirst()) {
            guard let before = a.balance, let after = b.balance else { continue }
            steps += 1
            if after - before == b.amount { down += 1 }
            if before - after == a.amount { up += 1 }
        }
        let byDay = (rows.first?.day).map { $0 > rows.last!.day } ?? false
        return (up == down ? byDay : up > down, max(up, down), steps)
    }

    public func statement(_ columns: StatementColumns, isDebt: Bool) throws -> Statement {
        guard columns.isClear else { throw StatementError.columnsUnclear }
        let (rows, problems) = entries(columns)
        guard let first = rows.map(\.day).min(), let last = rows.map(\.day).max() else { throw StatementError.nothingInside }
        let order = Self.order(rows), sorted = order.isNewestFirst ? rows.reversed() : rows
        // What is owed on a card isn't what the app calls a balance. And a column that explains nothing isn't one either.
        let hasBalance = !isDebt && order.matches * 2 >= order.steps
        return Statement(rows: sorted, problems: problems, firstDay: first, lastDay: last, lastBalance: hasBalance ? sorted.last?.balance : nil,
                         gaps: hasBalance ? order.steps - order.matches : 0)
    }
}

/// An amount as a bank writes it.
struct StatementAmount: Hashable, Sendable {
    let money: Money
    /// Set when it says "Dr" or "Cr" itself.
    let isOut: Bool?

    private static let signs: [(String, Bool)] = [("debit", true), ("credit", false), ("dr", true), ("cr", false), ("d", true), ("c", false)]

    /// What "Dr" or "Credit" in a column of its own says.
    static func isOut(sign text: String) -> Bool? {
        let word = text.lowercased().filter { $0.isLetter || $0 == "+" || $0 == "-" }
        return word == "-" ? true : word == "+" ? false : signs.first { $0.0 == word }?.1
    }

    init?(_ text: String) {
        guard text.contains(where: \.isNumber), text.utf8.count < 40 else { return nil }
        var rest = text.lowercased().filter { !$0.isWhitespace && $0 != "," && $0 != "₹" }
        var isNegative = false, isOut: Bool?
        for name in ["inr", "rs."] + ["rs"] where rest.hasPrefix(name) { rest.removeFirst(name.count) }
        if rest.hasSuffix(".") { rest.removeLast() }
        for (sign, out) in Self.signs where isOut == nil {
            for ending in ["(\(sign))", sign] where isOut == nil && rest.hasSuffix(ending) {
                rest.removeLast(ending.count)
                isOut = out
            }
        }
        if rest.hasPrefix("("), rest.hasSuffix(")") {
            rest = String(rest.dropFirst().dropLast())
            isNegative = true
        }
        if let sign = rest.first, "+-−".contains(sign) {
            rest.removeFirst()
            isNegative = isNegative || sign != "+"
        } else if let sign = rest.last, "-−".contains(sign) {
            rest.removeLast()
            isNegative = true
        }
        guard rest.first.map({ $0.isNumber || $0 == "." }) == true, let money = Money(decimal: rest) else { return nil }
        (self.money, self.isOut) = (isNegative ? -money : money, isOut)
    }
}

/// A date as a bank writes it. In `05/12/2026` only the rest of the file tells what the month is.
struct StatementDate: Hashable, Sendable {
    private let first, second, year: Int
    /// `first` is the day for sure.
    private let isCertain: Bool

    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
    private static let weekdays = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]

    init?(_ text: String) {
        guard text.utf8.count < 40, let start = text.first(where: { !$0.isWhitespace }), start.isNumber || start.isLetter else { return nil }
        // Excel counts days since 30 December 1899.
        if let value = Double(text), (20_000..<80_000).contains(value) {
            let day = Day(1899, 12, 30).adding(days: Int(value))
            (first, second, year, isCertain) = (day.day, day.month, day.year, true)
            return
        }
        var parts: [Substring] = [], rest = Substring(text)
        while let next = rest.first, parts.count < 4 {
            let isNumber = next.isNumber
            guard isNumber || next.isLetter else {
                rest.removeFirst()
                continue
            }
            let part = rest.prefix { isNumber ? $0.isNumber : $0.isLetter }
            rest = rest.dropFirst(part.count)
            parts.append(part)
        }
        if let word = parts.first?.lowercased(), word.count >= 3, Self.weekdays.contains(where: { $0.hasPrefix(word) }) { parts.removeFirst() }
        if let all = parts.first, all.count == 8, let number = Int(all) {
            // Without any signs between them.
            let isYearFirst = (1990...2100).contains(number / 10_000) && (1...12).contains(number / 100 % 100)
            (first, second, year) = isYearFirst ? (number % 100, number / 100 % 100, number / 10_000) : (number / 1_000_000, number / 10_000 % 100, number % 10_000)
            isCertain = true
        } else {
            guard parts.count >= 3 else { return nil }
            func month(_ part: Substring) -> Int? {
                let word = part.lowercased()
                return word.count < 3 ? nil : word == "sept" ? 9 : Self.months.firstIndex { $0.hasPrefix(word) }.map { $0 + 1 }
            }
            func fullYear(_ part: Substring) -> Int? { Int(part).flatMap { part.count == 4 ? $0 : part.count == 2 ? 2000 + $0 : nil } }
            func small(_ part: Substring) -> Int? { part.count <= 2 ? Int(part) : nil }
            if parts[0].count == 4, let y = Int(parts[0]), let m = month(parts[1]) ?? small(parts[1]), let d = small(parts[2]) {
                (first, second, year, isCertain) = (d, m, y, true)
            } else if let m = month(parts[1]), let d = small(parts[0]), let y = fullYear(parts[2]) {
                (first, second, year, isCertain) = (d, m, y, true)
            } else if let m = month(parts[0]), let d = small(parts[1]), let y = fullYear(parts[2]) {
                (first, second, year, isCertain) = (d, m, y, true)
            } else if let a = small(parts[0]), let b = small(parts[1]), let y = fullYear(parts[2]) {
                (first, second, year, isCertain) = (a, b, y, false)
            } else {
                return nil
            }
        }
        guard (1990...2100).contains(year) else { return nil }
    }

    /// Nil when there is no such day.
    func day(monthFirst: Bool) -> Day? {
        let (day, month) = monthFirst && !isCertain ? (second, first) : (first, second)
        guard (1...12).contains(month), (1...Month(year, month).dayCount).contains(day) else { return nil }
        return Day(year, month, day)
    }
}
