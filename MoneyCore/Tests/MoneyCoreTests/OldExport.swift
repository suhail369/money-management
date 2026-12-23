import Foundation
@testable import MoneyCore

/// Makes Excel files laid out like Money Manager's, with invented entries.
enum OldExport {
    struct Row {
        var date = "46379.5", account = "Main Bank", category = "🍜 Food", subcategory = "", note = "Lunch", amount = "250"
        var kind = "Exp.", description = "", original = "", currency = "INR"
    }

    static let titles = ["Period", "Accounts", "Category", "Subcategory", "Note", "INR", "Income/Expense", "Tag", "Description", "Amount", "Currency", "Accounts"]

    static func data(_ rows: [Row], titles: [String] = titles) throws -> Data {
        var strings: [String] = []
        func shared(_ text: String, _ cell: String) -> String {
            if text.isEmpty { return "" }
            strings.append(text)
            return "<c r=\"\(cell)\" t=\"s\"><v>\(strings.count - 1)</v></c>"
        }
        func number(_ text: String, _ cell: String) -> String { text.isEmpty ? "" : "<c r=\"\(cell)\"><v>\(text)</v></c>" }
        let letters = "ABCDEFGHIJKL".map(String.init)
        var lines = ["<row r=\"1\">" + zip(titles, letters).map { shared($0, "\($1)1") }.joined() + "</row>"]
        for (index, row) in rows.enumerated() {
            let r = index + 2
            lines.append("<row r=\"\(r)\">" + [
                number(row.date, "A\(r)"), shared(row.account, "B\(r)"), shared(row.category, "C\(r)"), shared(row.subcategory, "D\(r)"),
                shared(row.note, "E\(r)"), number(row.amount, "F\(r)"), shared(row.kind, "G\(r)"), shared(row.description, "I\(r)"),
                number(row.original.isEmpty ? row.amount : row.original, "J\(r)"), shared(row.currency, "K\(r)"), number(row.amount, "L\(r)"),
            ].joined() + "</row>")
        }
        let items = strings.map { "<si><t xml:space=\"preserve\">\($0.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;"))</t></si>" }
        return try workbook(sheet: lines.joined(), strings: items.joined())
    }

    static func workbook(sheet: String, strings: String) throws -> Data {
        let main = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""
        return try Packing.zip([
            ("xl/worksheets/sheet1.xml", Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><worksheet \(main)><sheetData>\(sheet)</sheetData></worksheet>".utf8)),
            ("xl/sharedStrings.xml", Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><sst \(main)>\(strings)</sst>".utf8)),
        ])
    }

    static func file(_ rows: [Row]) throws -> MoneyManagerFile { try MoneyManagerFile(data: data(rows)) }

    /// The number Excel stores for this day at the given hour.
    static func date(_ day: Day, hour: Double = 12) -> String { "\(Double(Day(1899, 12, 30).days(until: day)) + hour / 24)" }

    static func row(_ note: String = "Lunch", _ amount: String = "250", on day: Day = Sample.today, account: String = "Main Bank",
                    category: String = "🍜 Food", sub: String = "", kind: String = "Exp.", hour: Double = 12) -> Row {
        Row(date: date(day, hour: hour), account: account, category: category, subcategory: sub, note: note, amount: amount, kind: kind)
    }

    /// Such as `Fridge (1/6)` to `Fridge (6/6)`, a month apart.
    static func emi(_ note: String = "Fridge", _ amount: String = "1000", count: Int, from first: Day, account: String = "Blue Card CC") -> [Row] {
        (1...count).map { row("\(note) (\($0)/\(count))", amount, on: first.adding(months: $0 - 1), account: account, category: "🏠 Home") }
    }
}
