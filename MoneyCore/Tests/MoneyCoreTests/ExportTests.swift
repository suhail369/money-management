import Foundation
import Testing
@testable import MoneyCore

@Suite struct ExportTests {
    static let food = MoneyCategory(name: "Food", emoji: "🍔")
    static let groceries = MoneyCategory(name: "Groceries", parentID: food.id)
    let today = Sample.today

    func export(_ entries: [LedgerEntry], checkpoints: [Checkpoint] = [], plans: [EMIPlan] = []) -> LedgerExport {
        LedgerExport(ledger: Sample.ledger(entries, checkpoints, plans: plans), categories: CategoryTree([Self.food, Self.groceries]), today: today)
    }

    func entry(_ note: String = "", details: String = "", category: UUID? = nil, paise: Int64 = 25_050, day: Day = Sample.today, original: ForeignAmount? = nil) -> LedgerEntry {
        LedgerEntry(kind: .expense, day: day, createdAt: Sample.at(21), amount: Money(paise: paise), original: original, accountID: Sample.bank, categoryID: category, note: note, details: details)
    }

    /// Without the mark at the start.
    func lines(_ export: LedgerExport) throws -> [String] {
        #expect(export.csv.starts(with: [0xEF, 0xBB, 0xBF]))
        return try #require(String(data: export.csv.dropFirst(3), encoding: .utf8)).components(separatedBy: "\r\n")
    }

    @Test func csvHasOneLineForEachEntryNewestFirst() throws {
        let entries = [
            entry("Lunch", category: Self.food.id, day: Day(2026, 12, 1), original: ForeignAmount(thousandths: 12_500, code: "USD")),
            Sample.transfer(2_000, from: Sample.bank, to: Sample.soloCard, fee: 10, day: Day(2026, 12, 20)),
            entry("Rice", category: Self.groceries.id, paise: 5),
            Sample.spend(70, from: Sample.family, day: Day(2025, 1, 2)),
        ]
        #expect(try lines(export(entries)) == [
            "Date,Type,Amount,Fee,Account,To account,Belongs to,Category,Sub-category,Note,Description,EMI,Original amount,Original currency",
            "2026-12-23,Expense,0.05,,Main Bank,,Me,Food,Groceries,Rice,,,,",
            "2026-12-20,Transfer,2000.00,10.00,Main Bank,Solo Card,Me,,,,,,,",
            "2026-12-01,Expense,250.50,,Main Bank,,Me,Food,,Lunch,,,12.50,USD",
            "2025-01-02,Expense,70.00,,Parent Bank,,Family,,,,,,,",
            "",
        ])
    }

    @Test(arguments: [
        ("Tea, coffee", "\"Tea, coffee\""), (#"The "big" one"#, #""The ""big"" one""#), ("Two\nlines", "\"Two\nlines\""), ("🍛 दाल", "🍛 दाल"),
        // A spreadsheet would run these as formulas.
        ("=1+1", "'=1+1"), ("+ tip", "'+ tip"), ("-5% off", "'-5% off"), ("@home", "'@home"), ("\tTabbed", "'\tTabbed"), ("=A1,B1", "\"'=A1,B1\""),
        ("5 - 3", "5 - 3"),
    ])
    func csvKeepsTextInOneCell(note: String, cell: String) throws {
        let text = try lines(export([entry(note)])).dropFirst().joined(separator: "\r\n")
        #expect(text == "2026-12-23,Expense,250.50,,Main Bank,,Me,,,\(cell),,,,\r\n")
    }

    #if os(macOS)
    /// The parts of the Excel file, unpacked by the Mac's own tool.
    func parts(_ export: LedgerExport) throws -> (Set<String>, (String) throws -> XMLDocument) {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).xlsx")
        try export.excel().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let unzip = try Process.run(URL(filePath: "/usr/bin/unzip"), arguments: ["-q", file.path, "-d", folder.path])
        unzip.waitUntilExit()
        #expect(unzip.terminationStatus == 0)
        let names = FileManager.default.enumerator(atPath: folder.path)?.compactMap { $0 as? String }.filter { $0.contains(".") && !$0.hasSuffix("_rels") } ?? []
        return (Set(names), { try XMLDocument(contentsOf: folder.appending(path: $0)) })
    }

    func cells(_ sheet: XMLDocument, row: Int) throws -> [String: String] {
        let cells = try sheet.nodes(forXPath: "//*[local-name()='row'][@r='\(row)']/*[local-name()='c']").compactMap { $0 as? XMLElement }
        return Dictionary(uniqueKeysWithValues: cells.map { ($0.attribute(forName: "r")?.stringValue ?? "", $0.stringValue ?? "") })
    }

    @Test func excelHasRealDatesAndNumbers() throws {
        let (names, open) = try parts(export([entry("=1+1 & <b>\"Rice\"</b>\u{1}", details: " Two\nlines ", category: Self.groceries.id)]))
        #expect(names == ["[Content_Types].xml", "_rels/.rels", "xl/workbook.xml", "xl/_rels/workbook.xml.rels", "xl/styles.xml", "xl/worksheets/sheet1.xml", "xl/worksheets/sheet2.xml"])
        for name in names { _ = try open(name) }
        let sheet = try open("xl/worksheets/sheet1.xml")
        #expect(try cells(sheet, row: 1)["K1"] == "Description")
        let row = try cells(sheet, row: 2)
        // Excel counts days from 30 December 1899.
        #expect(row["A2"] == "46379")
        #expect(row["C2"] == "250.50")
        #expect(row["D2"] == nil)
        #expect(row["H2"] == "Food")
        #expect(row["J2"] == "=1+1 & <b>\"Rice\"</b>")
        #expect(row["K2"] == " Two\nlines ")
        #expect(try sheet.nodes(forXPath: "//*[local-name()='f']").isEmpty)
        #expect(try cells(sheet, row: 3).isEmpty)
    }

    @Test func excelListsAccountsAsTheyAreToday() throws {
        let checkpoints = [Sample.confirmed(.account(Sample.bank), rupees: -500), Sample.confirmed(.account(Sample.soloCard), rupees: 70_000),
                           Sample.confirmed(.limitGroup(Sample.shared), rupees: 150_000, day: 20)]
        let sheet = try parts(export([], checkpoints: checkpoints)).1("xl/worksheets/sheet2.xml")
        #expect(try cells(sheet, row: 1) == ["A1": "Account", "B1": "Type", "C1": "Belongs to", "D1": "Balance", "E1": "Limit shared with", "F1": "Card limit",
                                             "G1": "Limit left", "H1": "Last confirmed", "I1": "Statement day", "J1": "Due day"])
        #expect(try cells(sheet, row: 2) == ["A2": "Main Bank", "B2": "Bank", "C2": "Me", "D2": "-500.00", "H2": "46379"])
        #expect(try cells(sheet, row: 4) == ["A4": "Parent Bank", "B4": "Bank", "C4": "Family"])
        #expect(try cells(sheet, row: 6) == ["A6": "Solo Card", "B6": "Credit card", "C6": "Me", "F6": "100000.00", "G6": "70000.00", "H6": "46379"])
        #expect(try cells(sheet, row: 7) == ["A7": "Card A", "B7": "Credit card", "C7": "Me", "E7": "Shared", "F7": "200000.00", "G7": "150000.00", "H7": "46376"])
    }

    @Test func excelListsTheDaysOfACard() throws {
        let card = Account(name: "Blue Card", group: .creditCard, billDays: BillDays(statement: 6, due: 26, since: today))
        let file = LedgerExport(ledger: Ledger(accounts: [card]), categories: CategoryTree(), today: today)
        #expect(try cells(parts(file).1("xl/worksheets/sheet2.xml"), row: 2) == ["A2": "Blue Card", "B2": "Credit card", "C2": "Me", "I2": "6", "J2": "26"])
    }

    /// The entries hold the instalments, so what was bought gets a sheet of its own.
    @Test func excelListsWhatWasBoughtOnEMI() throws {
        let plan = EMIPlan(cardID: Sample.soloCard, purchasePrice: Money(rupees: 60_000), instalmentAmount: Money(rupees: 5_415), count: 12, firstDay: Day(2026, 11, 23),
                           purchaseDay: Day(2026, 10, 30), createdAt: Sample.at(9), categoryID: Self.groceries.id, note: "Phone")
        let entries = plan.missingEntries(posted: [], through: today)
        #expect(try lines(export(entries, plans: [plan])).dropFirst().first == "2026-12-23,Expense,5415.00,,Solo Card,,Me,Food,Groceries,Phone,,2 of 12,,")
        let (names, open) = try parts(export(entries, plans: [plan]))
        #expect(names.contains("xl/worksheets/sheet3.xml"))
        let sheet = try open("xl/worksheets/sheet3.xml")
        #expect(try cells(sheet, row: 1) == ["A1": "Bought", "B1": "Note", "C1": "Card", "D1": "Belongs to", "E1": "Category", "F1": "Price", "G1": "Each month", "H1": "Months",
                                             "I1": "First instalment", "J1": "Interest", "K1": "Instalments so far", "L1": "Still to come"])
        #expect(try cells(sheet, row: 2) == ["A2": "46325", "B2": "Phone", "C2": "Solo Card", "D2": "Me", "E2": "Food, Groceries", "F2": "60000.00", "G2": "5415.00", "H2": "12",
                                             "I2": "46349", "J2": "4980.00", "K2": "2", "L2": "54150.00"])
    }

    /// Excel refuses the whole file when one cell is longer than this.
    @Test func excelCutsTextThatIsTooLong() throws {
        let sheet = try parts(export([entry(details: String(repeating: "🍛", count: 20_000))])).1("xl/worksheets/sheet1.xml")
        #expect(try #require(cells(sheet, row: 2)["K2"]).utf16.count == 32_766)
    }

    @Test func tenThousandEntriesAreQuick() throws {
        let export = export((0..<10_000).map { entry("Note \($0)", category: Self.food.id) })
        #expect(try ContinuousClock().measure { _ = (export.csv, try export.excel()) } < .seconds(5))
    }
    #endif
}
