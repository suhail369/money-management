import Foundation
import Testing
@testable import MoneyCore

@Suite struct SpreadsheetTests {
    @Test func cellsAreReadByTheirPlace() throws {
        let sheet = """
            <row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="s"><v>1</v></c></row>
            <row r="4"><c r="B4"><v>12.5</v></c><c r="AA4" t="inlineStr"><is><t>In</t><t>line</t></is></c><c r="D4" s="1"/></row>
            """
        // Text in two styles is in two parts, and `rPh` is only a reading aid.
        let strings = "<si><t>Tea &amp; milk</t></si><si><r><t xml:space=\"preserve\">Two </t></r><r><t>parts</t></r><rPh><t>no</t></rPh></si>"
        let rows = try Spreadsheet.rows(OldExport.workbook(sheet: sheet, strings: strings))
        #expect(rows == [
            .init(number: 1, cells: ["A": "Tea & milk", "C": "Two parts"]),
            .init(number: 4, cells: ["B": "12.5", "AA": "Inline"]),
        ])
    }

    @Test func theAppsOwnExcelFileOpens() throws {
        let export = LedgerExport(ledger: Sample.ledger([Sample.spend(70)]), categories: CategoryTree(), today: Sample.today)
        let rows = try Spreadsheet.rows(export.excel())
        #expect(rows.count == 2)
        #expect(rows.first?.cells["A"] == "Date")
    }
}

@Suite struct MoneyManagerFileTests {
    let india = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    @Test func rowsKeepEverythingTheOldAppKnew() throws {
        var income = OldExport.row(" Salary ", "75312.5", on: Day(2026, 12, 1), category: "💰 Salary", kind: "Income")
        income.description = " December "
        let data = try OldExport.data([OldExport.row("Tea & milk", "20.05", account: "Cash ", category: "🍜 Food", sub: "Junk Food ", hour: 18.5), income])
        let file = try MoneyManagerFile(data: data, calendar: india)
        #expect(file.problems.isEmpty)
        #expect(file.rows.map(\.kind) == [.expense, .income])
        #expect(file.rows.map(\.day) == [Sample.today, Day(2026, 12, 1)])
        #expect(file.rows.map(\.amount) == [Money(paise: 2_005), Money(paise: 7_531_250)])
        #expect(file.rows.map(\.account) == ["Cash", "Main Bank"])
        #expect(file.rows.map(\.category) == ["🍜 Food", "💰 Salary"])
        #expect(file.rows.map(\.subcategory) == ["Junk Food", ""])
        #expect(file.rows.map(\.note) == ["Tea & milk", "Salary"])
        #expect(file.rows.map(\.details) == ["", "December"])
        #expect(file.rows.first?.at == Sample.at(18).addingTimeInterval(1_800))
        #expect(file.firstDay == Day(2026, 12, 1) && file.lastDay == Sample.today)
    }

    @Test func amountsWithTinyErrorsAreRounded() throws {
        let file = try OldExport.file(["917341.0600000001", "14.99000000000024", "0.1", "0", "1E3"].map { OldExport.row("A", $0) })
        #expect(file.rows.map(\.amount.paise) == [91_734_106, 1_499, 10, 0, 100_000])
    }

    @Test func balanceCorrectionsAreLeftOut() throws {
        let file = try OldExport.file([
            OldExport.row(),
            OldExport.row("Difference", "500", category: "Modified Bal.", kind: "Income Balance"),
            OldExport.row("Difference", "500", category: "Modified Bal.", kind: "Expense Balance"),
            // Older versions wrote them as income.
            OldExport.row("Difference", "9000", account: "Old Card", category: "Modified Bal.", kind: "Income"),
        ])
        #expect(file.rows.count == 1)
        #expect(file.corrections == 3)
        #expect(file.unusedAccounts == ["Old Card"])
        #expect(file.problems.isEmpty)
    }

    @Test func anotherCurrencyIsKept() throws {
        var app = OldExport.row("App", "438.7"), plain = app
        (app.original, app.currency, app.description) = ("4.6", "USD", "For the Mac")
        (plain.original, plain.currency) = ("20", "USD")
        let file = try OldExport.file([app, plain])
        #expect(file.rows.map(\.amount) == [Money(paise: 43_870), Money(paise: 43_870)])
        #expect(file.rows.map(\.original) == [ForeignAmount(thousandths: 4_600, code: "USD"), ForeignAmount(thousandths: 20_000, code: "USD")])
        #expect(file.rows.map(\.details) == ["For the Mac", ""])
        // The description of a repayment keeps it, because something on EMI has no other currency.
        #expect(file.rows.map(\.detailsWithOriginal) == ["For the Mac\nOriginal amount: US$4.60", "Original amount: US$20"])
    }

    @Test func anUnknownCurrencyStaysInTheDescription() throws {
        var odd = OldExport.row("Beads", "10")
        (odd.original, odd.currency) = ("7", "Shells")
        let row = try #require(try OldExport.file([odd]).rows.first)
        #expect(row.original == nil && row.details == "Original amount: 7.00 Shells")
    }

    @Test func anExpenseBelowZeroIsARefund() throws {
        let file = try OldExport.file([OldExport.row("Shoes back", "-900")])
        #expect(file.rows.map(\.kind) == [.refund])
        #expect(file.rows.map(\.amount) == [Money(rupees: 900)])
    }

    @Test func rowsThatCantBeReadAreNamed() throws {
        var noDate = OldExport.row(), noAccount = OldExport.row()
        noDate.date = ""
        noAccount.account = " "
        let file = try OldExport.file([
            OldExport.row(), noDate, OldExport.row("A", "lots"), noAccount, OldExport.row("To card", kind: "Transfer-Out"),
            OldExport.row("A", "-5", kind: "Income"), OldExport.row("A", "99999999999999999"),
        ])
        #expect(file.rows.count == 1)
        #expect(file.problems.map(\.row) == [3, 4, 5, 6, 7, 8])
        #expect(file.problems.map(\.reason) == [
            "The date can't be read", "The amount can't be read", "It has no account", "“Transfer-Out” can't be imported yet",
            "The income is below zero", "The amount can't be read",
        ])
    }

    @Test func otherFilesAreRefused() throws {
        #expect(throws: ImportError.notExcel) { try MoneyManagerFile(data: Data("Date,Amount".utf8)) }
        #expect(throws: ImportError.notMoneyManager) { try MoneyManagerFile(data: Packing.zip([("a.txt", Data())])) }
        #expect(throws: ImportError.notMoneyManager) { try MoneyManagerFile(data: OldExport.data([], titles: ["Date", "Amount"])) }
        #expect(throws: ImportError.nothingInside) { try MoneyManagerFile(data: OldExport.data([])) }
        #expect(throws: ImportError.otherCurrency("USD")) {
            try MoneyManagerFile(data: OldExport.data([OldExport.row()], titles: OldExport.titles.map { $0 == "INR" ? "USD" : $0 }))
        }
        var damaged = try OldExport.data([OldExport.row()])
        damaged[90] ^= 0x10
        #expect(throws: ImportError.damaged) { try MoneyManagerFile(data: damaged) }
    }

    @Test func anEntryHasTheSameIDInEveryExport() throws {
        let tea = OldExport.row("Tea", "10"), lunch = OldExport.row("Lunch", "80")
        let first = try OldExport.file([tea, lunch, tea]), later = try OldExport.file([OldExport.row("New", "5"), tea, tea, lunch])
        // The same entry twice is two entries.
        #expect(Set(first.rows.map(\.id)).count == 3)
        #expect(Set(first.rows.map(\.id)).isSubset(of: Set(later.rows.map(\.id))))
        // Travelling changes the moment of an entry, but not which one it is.
        let abroad = try MoneyManagerFile(data: OldExport.data([tea]), calendar: india)
        #expect(try #require(abroad.rows.first).id == first.rows.first?.id)
    }
}
