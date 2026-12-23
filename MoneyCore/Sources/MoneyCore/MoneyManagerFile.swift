import Foundation

public enum ImportError: LocalizedError, Equatable {
    case notExcel, notMoneyManager, nothingInside, damaged
    case otherCurrency(String)

    public var errorDescription: String? {
        switch self {
        case .notExcel: "The app can't read this file. In Money Manager, use “Export data to Excel”, then choose that file."
        case .notMoneyManager: "This Excel file isn't from Money Manager. In Money Manager, use “Export data to Excel”, then choose that file."
        case .nothingInside: "There are no entries in this file."
        case .damaged: "This file is damaged. Export it from Money Manager again."
        case .otherCurrency(let code): "This file counts in \(code). Only files in rupees can be imported."
        }
    }
}

/// The entries in a file made with Money Manager's "Export data to Excel".
public struct MoneyManagerFile: Equatable, Sendable {
    /// A row that can't be imported, by its number in the file.
    public struct Problem: Hashable, Sendable {
        public let row: Int
        public let reason: String
    }

    struct Row: Hashable, Sendable {
        /// The same in every export, as long as the entry isn't changed in Money Manager.
        let id: UUID
        let kind: EntryKind
        let day: Day
        let at: Date
        let amount: Money
        /// Names as Money Manager had them, without spaces around them. A sub-category can be empty.
        let account, category, subcategory: String
        let note, details: String
        let original: ForeignAmount?

        /// For an instalment, which has no other currency in the app.
        var detailsWithOriginal: String { MoneyManagerFile.details(details, original: original?.formatted()) }
    }

    let rows: [Row]
    public let problems: [Problem]
    /// Rows Money Manager added when a balance was typed in. They aren't income or spending, so they are left out.
    public let corrections: Int
    /// Accounts with nothing but such corrections.
    public let unusedAccounts: [String]
    public let firstDay, lastDay: Day

    public init(data: Data, calendar: Calendar = .current) throws {
        guard data.starts(with: Data("PK".utf8)) else { throw ImportError.notExcel }
        let sheet: [Spreadsheet.Row]
        do { sheet = try Spreadsheet.rows(data) } catch { throw ImportError.damaged }
        guard let titles = sheet.first, let columns = Columns(titles.cells) else { throw ImportError.notMoneyManager }
        guard columns.currency == "INR" else { throw ImportError.otherCurrency(columns.currency) }

        var rows: [Row] = [], problems: [Problem] = [], corrected: [String] = [], copies: [String: Int] = [:]
        for row in sheet.dropFirst() where !row.cells.isEmpty {
            func text(_ column: String?) -> String { column.flatMap { row.cells[$0] }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
            let kindName = text(columns.kind), account = text(columns.account), category = text(columns.category)
            if kindName.hasSuffix("Balance") || category == "Modified Bal." {
                corrected.append(account)
                continue
            }
            func skip(_ reason: String) { problems.append(Problem(row: row.number, reason: reason)) }
            guard let isIncome = ["Exp.": false, "Expense": false, "Income": true][kindName] else { skip("“\(kindName)” can't be imported yet"); continue }
            guard let (day, seconds) = Self.date(text(columns.date)) else { skip("The date can't be read"); continue }
            guard let amount = Money(decimal: text(columns.amount)) else { skip("The amount can't be read"); continue }
            guard !account.isEmpty else { skip("It has no account"); continue }
            if isIncome, amount.isNegative { skip("The income is below zero"); continue }

            let subcategory = text(columns.subcategory), note = text(columns.note), description = text(columns.description)
            let content = [day.isoText, "\(seconds)", account, kindName, category, subcategory, note, "\(amount.paise)", description].joined(separator: "\u{1F}")
            copies[content, default: 0] += 1
            let originalCurrency = text(columns.originalCurrency), originalAmount = Money(decimal: text(columns.original))
            let original = ForeignAmount(originalAmount.map { abs($0.decimal) }, code: originalCurrency.uppercased())
            // A currency the app doesn't know stays readable.
            let unknown = original != nil || originalCurrency.isEmpty || originalCurrency == columns.currency ? nil : originalAmount.map { "\($0.plainText) \(originalCurrency)" }
            rows.append(Row(id: UUID(hashing: "\(content)\u{1F}\(copies[content]!)"), kind: isIncome ? .income : amount.isNegative ? .refund : .expense,
                            day: day, at: Self.moment(day, seconds, calendar), amount: amount.isNegative ? -amount : amount, account: account,
                            category: category, subcategory: subcategory, note: note,
                            details: Self.details(description, original: unknown), original: original))
        }
        let days = rows.map(\.day)
        guard let first = days.min(), let last = days.max() else { throw ImportError.nothingInside }
        (firstDay, lastDay) = (first, last)
        self.rows = rows
        self.problems = problems
        self.corrections = corrected.count
        unusedAccounts = Set(corrected).subtracting(rows.map(\.account)).filter { !$0.isEmpty }.sorted()
    }

    private static func details(_ description: String, original: String?) -> String {
        [description, original.map { "Original amount: \($0)" } ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Which letter each column has. "Accounts" comes twice, and only the first one is a name.
    private struct Columns {
        let date, account, category, kind, amount: String
        let subcategory, note, description, original, originalCurrency: String?
        /// The amount column is titled with the currency everything is counted in.
        let currency: String

        init?(_ titles: [String: String]) {
            let letters = titles.keys.sorted { ($0.count, $0) < ($1.count, $1) }
            func column(_ title: String) -> String? { letters.first { titles[$0]?.lowercased() == title } }
            guard let date = column("period"), let account = column("accounts"), let category = column("category"), let kind = column("income/expense"),
                  let place = letters.firstIndex(of: kind), place > 0 else { return nil }
            (self.date, self.account, self.category, self.kind, amount) = (date, account, category, kind, letters[place - 1])
            currency = titles[amount] ?? ""
            (subcategory, note, description) = (column("subcategory"), column("note"), column("description"))
            (original, originalCurrency) = (column("amount"), column("currency"))
        }
    }

    /// Excel counts days since 30 December 1899, with the time as a part of a day.
    private static func date(_ text: String) -> (day: Day, seconds: Int)? {
        guard let value = Double(text), (1..<2_958_466).contains(value) else { return nil }
        let seconds = Int((value * 86_400).rounded())
        return (Day(1899, 12, 30).adding(days: seconds / 86_400), seconds % 86_400)
    }

    private static func moment(_ day: Day, _ seconds: Int, _ calendar: Calendar) -> Date {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let time = DateComponents(year: day.year, month: day.month, day: day.day, hour: seconds / 3_600, minute: seconds / 60 % 60, second: seconds % 60)
        return gregorian.date(from: time) ?? day.date(calendar: calendar)
    }
}
