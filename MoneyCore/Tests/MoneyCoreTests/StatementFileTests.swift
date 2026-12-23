import Foundation
import Testing
@testable import MoneyCore

/// Invented statements, in the layouts banks use.
enum SampleStatement {
    static let comma = """
        Date,Narration,Chq./Ref.No.,Value Dt,Withdrawal Amt.,Deposit Amt.,Closing Balance
        01/12/26,UPI-TEA STALL-0001,0001,01/12/26,120.00,,"9,880.00"
        05/12/26,NEFT SALARY NORTHWIND,0002,05/12/26,,"45,000.00","54,880.00"
        09/12/26,ATM CASH 0042,0003,09/12/26,"2,000.00",,"52,880.00"
        """

    static func read(_ text: String, isDebt: Bool = false) throws -> Statement { try read(Data(text.utf8), isDebt: isDebt) }

    static func read(_ data: Data, isDebt: Bool = false) throws -> Statement {
        let file = try StatementFile(data: data)
        return try file.statement(file.columns(isDebt: isDebt), isDebt: isDebt)
    }
}

private extension Statement {
    var amounts: [Int64] { rows.map(\.amount.paise) }
    var days: [Day] { rows.map(\.day) }
    var texts: [String] { rows.map(\.text) }
}

@Suite struct StatementFileTests {
    private func read(_ text: String, isDebt: Bool = false) throws -> Statement { try SampleStatement.read(text, isDebt: isDebt) }

    // MARK: Kinds of files

    @Test func commasWithSeparateMoneyOutAndIn() throws {
        let statement = try read(SampleStatement.comma)
        #expect(statement.amounts == [-12_000, 4_500_000, -200_000])
        #expect(statement.days == [Day(2026, 12, 1), Day(2026, 12, 5), Day(2026, 12, 9)])
        #expect(statement.texts == ["UPI-TEA STALL-0001", "NEFT SALARY NORTHWIND", "ATM CASH 0042"])
        #expect(statement.firstDay == Day(2026, 12, 1) && statement.lastDay == Day(2026, 12, 9))
        #expect(statement.lastBalance == Money(rupees: 52_880))
        #expect(statement.gaps == 0 && statement.problems.isEmpty)
    }

    @Test func bankDetailsAboveAndTotalsBelowAreSkipped() throws {
        let statement = try read("""
            BLUE BANK LTD
            Name :,A PERSON,,,,
            Statement From : 01/12/2026,To : 23/12/2026

            Txn Date,Value Date,Description,Ref No./Cheque No.,Debit,Credit,Balance
            ********,********,********,********,********,********,********
            1 Dec 2026,1 Dec 2026,TO TRANSFER,,500.00,,"1,500.00"
            2 Dec 2026,2 Dec 2026,BY TRANSFER,,,250.00,"1,750.00"
            ********,********,********,********,********,********,********
            Total,,,,500.00,250.00,
            Opening Balance,Dr Count,Cr Count,Debits,Credits,Closing Bal
            "2,000.00",1,1,500.00,250.00,"1,750.00"
            Generated On 23/12/2026 10:00,,,,,,
            **This is a computer generated statement
            """)
        #expect(statement.amounts == [-50_000, 25_000])
        #expect(statement.problems.isEmpty)
    }

    @Test func tabsSemicolonsAndOtherSigns() throws {
        for sign in ["\t", ";", "|", "~|~"] {
            let text = ["Tran Date", "CHQNO", "PARTICULARS", "DR", "CR", "BAL"].joined(separator: sign) + "\r\n"
                + ["05-12-2026", "", "Rent, December", "12,000.00", " ", "1,20,000.50"].joined(separator: sign) + "\r\n"
                + ["06-12-2026", "", "Interest", "", "10.25", "1,20,010.75"].joined(separator: sign) + "\r\n"
            let statement = try read(text)
            #expect(statement.amounts == [-1_200_000, 1_025], "\(sign)")
            #expect(statement.texts == ["Rent, December", "Interest"], "\(sign)")
            #expect(statement.lastBalance == Money(paise: 12_001_075), "\(sign)")
        }
    }

    @Test func quotesAndLineBreaksInsideACell() throws {
        let statement = try read("""
            Date,Description,Amount,Dr/Cr
            05/12/2026,"Shop ""Corner""
            second line, more",150.00,Dr
            06/12/2026,6" pipe,20.00,Dr
            07/12/2026,="0042",40.00,Cr
            08/12/2026,"never closed,30.00,Dr
            """)
        #expect(statement.texts == ["Shop \"Corner\" second line, more", "6\" pipe", "0042", "\"never closed"])
        #expect(statement.amounts == [-15_000, -2_000, 4_000, -3_000])
    }

    @Test func aWebTableSavedAsExcel() throws {
        let statement = try read("""
            <html><head><style>td { color: red }</style></head><body>
            <table><tr><td colspan=2>Account</td><td>0042</td></tr></table>
            <TABLE border="1"><TR><TH>Transaction Date</TH><TH>Transaction Remarks</TH><TH>Withdrawal Amount (INR )</TH><TH>Deposit Amount (INR )</TH><TH>Balance (INR )</TH></TR>
            <tr><td>05/12/2026</td><td>Tea &amp; milk<br>two&nbsp;cups</td><td>40.00</td><td>0.00</td><td>960.00</td></tr>
            <tr><td>06/12/2026<td>Refund &#8377;<td>0.00<td>15.00<td>975.00
            </TABLE></body></html>
            """)
        #expect(statement.amounts == [-4_000, 1_500])
        #expect(statement.texts == ["Tea & milk two cups", "Refund ₹"])
    }

    @Test func anExcelFileSavedAsXML() throws {
        let statement = try read("""
            <?xml version="1.0"?>
            <Workbook xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet"><Worksheet ss:Name="A"><Table>
            <Row><Cell><Data ss:Type="String">Date</Data></Cell><Cell><Data ss:Type="String">Particulars</Data></Cell><Cell><Data ss:Type="String">Debit</Data></Cell><Cell><Data ss:Type="String">Credit</Data></Cell></Row>
            <Row><Cell><Data ss:Type="DateTime">2026-12-05T00:00:00.000</Data></Cell><Cell><Data ss:Type="String">Salary</Data></Cell><Cell ss:Index="4"><Data ss:Type="Number">45000</Data></Cell></Row>
            </Table></Worksheet></Workbook>
            """)
        #expect(statement.amounts == [4_500_000])
        #expect(statement.days == [Day(2026, 12, 5)])
    }

    @Test func excelWithRealDatesAndNumbers() throws {
        let sheet = """
            <row r="1"><c r="B1" t="inlineStr"><is><t>Blue Bank</t></is></c></row>
            <row r="3"><c r="B3" t="inlineStr"><is><t>Date</t></is></c><c r="C3" t="inlineStr"><is><t>Details</t></is></c><c r="D3" t="inlineStr"><is><t>Debit</t></is></c><c r="E3" t="inlineStr"><is><t>Credit</t></is></c></row>
            <row r="4"><c r="B4"><v>46361</v></c><c r="C4" t="inlineStr"><is><t>Tea</t></is></c><c r="D4"><v>14.99000000000024</v></c></row>
            <row r="5"><c r="B5"><v>46362.5</v></c><c r="C5" t="inlineStr"><is><t>Gift</t></is></c><c r="E5"><v>100</v></c></row>
            """
        let statement = try SampleStatement.read(OldExport.workbook(sheet: sheet, strings: ""))
        #expect(statement.days == [Day(2026, 12, 5), Day(2026, 12, 6)])
        #expect(statement.amounts == [-1_499, 10_000])
        #expect(statement.rows.map(\.id) == [4, 5])
    }

    @Test func otherEncodings() throws {
        let text = SampleStatement.comma.replacingOccurrences(of: "TEA STALL", with: "CAFÉ")
        for encoding in [String.Encoding.utf8, .utf16, .utf16LittleEndian, .windowsCP1252] {
            #expect(try SampleStatement.read(text.data(using: encoding)!).texts.first == "UPI-CAFÉ-0001", "\(encoding)")
        }
        #expect(try SampleStatement.read(Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)).rows.count == 3)
    }

    @Test func filesThatCannotBeRead() {
        func error(_ data: Data) -> StatementError? { #expect(throws: StatementError.self) { try SampleStatement.read(data) } }
        #expect(error(Data("%PDF-1.7".utf8)) == .pdf)
        #expect(error(Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + Data(count: 600)) == .oldExcel)
        #expect(error(Data("PK broken".utf8)) == .damaged)
        #expect(error(Data()) == .noTable)
        #expect(error(Data([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 13, 1, 2, 0, 3, 0, 0, 0, 9])) == .notReadable)
        #expect(error(Data("Hello, this is a letter.\nNothing to see.".utf8)) == .noTable)
        #expect(error(Data("Date,Description,Debit,Credit,Balance\n".utf8)) == .nothingInside)
    }

    // MARK: Amounts

    @Test func amountsInEveryStyle() {
        let styles: [(String, Int64?, Bool?)] = [
            ("1,20,000.50", 12_000_050, nil), ("₹ 500", 50_000, nil), ("Rs.500.5", 50_050, nil), ("INR 500", 50_000, nil), ("(500.00)", -50_000, nil),
            ("-500", -50_000, nil), ("−500", -50_000, nil), ("500.00-", -50_000, nil), ("+500.00", 50_000, nil), ("500.00 Dr", 50_000, true), ("500.00Cr.", 50_000, false),
            ("500.00 (Cr)", 50_000, false), ("1.2E3", 120_000, nil), ("0.1", 10, nil), ("14.99000000000024", 1_499, nil), ("", nil, nil), ("-", nil, nil), ("abc", nil, nil),
            ("12/05/2026", nil, nil), ("1.2.3", nil, nil), ("99999999999999999999", nil, nil),
        ]
        for (text, paise, isOut) in styles {
            let amount = StatementAmount(text)
            #expect(amount?.money.paise == paise, "\(text)")
            #expect(amount?.isOut == isOut, "\(text)")
        }
    }

    @Test func oneAmountColumnWithItsOwnSign() throws {
        let signed = "Date,Details,Amount\n05/12/2026,Tea,-40\n06/12/2026,Salary,900\n"
        #expect(try read(signed).amounts == [-4_000, 90_000])
        // A card's statement counts what you owe.
        let card = "Date,Transaction Details,Amount (in Rs)\n05/12/2026,Shoes,900.00\n06/12/2026,Payment,500.00 Cr\n07/12/2026,Return,-100.00\n"
        #expect(try read(card, isDebt: true).amounts == [-90_000, 50_000, 10_000])
    }

    @Test func aSeparateColumnForDebitAndCredit() throws {
        let twice = "Sl. No.,Date,Description,Chq / Ref No.,Amount,Dr / Cr,Balance,Dr / Cr\n1,05/12/2026,Tea,1,40.00,DR,60.00,DR\n2,06/12/2026,Gift,2,100.00,CR,40.00,CR\n"
        let statement = try read(twice)
        #expect(statement.amounts == [-4_000, 10_000])
        #expect(statement.lastBalance == Money(rupees: 40) && statement.gaps == 0)
        // Only money in is marked, and the amount abroad isn't the one that counts.
        let card = "Date,Sr.No.,Transaction Details,Intl.Amount,Amount(in Rs),BillingAmountSign\n05/12/2026,1,App,4.60,438.70,\n06/12/2026,2,Payment,0,500.00,CR\n"
        #expect(try read(card, isDebt: true).amounts == [-43_870, 50_000])
    }

    @Test func aTypeColumnThatSaysSomethingElse() throws {
        let statement = try read("Transaction Type,Date,Description,Amount,Debit/Credit\nUPI,05/12/2026,Tea,40.00,Debit\nCard,06/12/2026,Gift,100.00,Credit\n")
        #expect(statement.amounts == [-4_000, 10_000])
    }

    @Test func amountsThatPointNowhereNeedAnAnswer() throws {
        let file = try StatementFile(data: Data("Date,Details,Amount\n05/12/2026,Tea,40\n06/12/2026,Cake,90\n".utf8))
        var columns = file.columns(isDebt: false)
        #expect(!columns.isClear && columns.amount == 2)
        #expect(throws: StatementError.columnsUnclear) { try file.statement(columns, isDebt: false) }
        columns.plainIsOut = true
        #expect(try file.statement(columns, isDebt: false).amounts == [-4_000, -9_000])
        columns.plainIsOut = false
        #expect(try file.statement(columns, isDebt: false).amounts == [4_000, 9_000])
    }

    // MARK: Dates

    @Test func datesInEveryStyle() {
        let day = Day(2026, 12, 5)
        for text in ["05/12/2026", "5-12-26", "05.12.2026", "05/12/2026 14:33:21", "5 Dec 2026", "05-DEC-26", "05Dec2026", "5 December, 2026", "Dec 5, 2026", "Sat, 5 Dec 2026",
                     "2026-12-05", "2026-12-05T10:00:00.000", "2026/12/05", "20261205", "05122026", "46361", "46361.75", "5 Sept 2026"] {
            #expect(StatementDate(text)?.day(monthFirst: false) == (text.contains("Sept") ? Day(2026, 9, 5) : day), "\(text)")
        }
        for text in ["", "Total", "31/02/2026", "05/13/2026", "5 Dec", "123", "1,234.50", "05/12/1826"] { #expect(StatementDate(text)?.day(monthFirst: false) == nil, "\(text)") }
        #expect(StatementDate("12/05/2026")?.day(monthFirst: true) == day)
        #expect(StatementDate("5 Dec 2026")?.day(monthFirst: true) == day)
        #expect(StatementDate("2026-12-05")?.day(monthFirst: true) == day)
    }

    @Test func theWholeFileHasOneDateOrder() throws {
        let statement = try read("Date,Details,Debit,Credit\n12/05/2026,Tea,40,\n12/20/2026,Gift,,100\n")
        #expect(statement.days == [Day(2026, 12, 5), Day(2026, 12, 20)])
    }

    @Test func rowsWithoutAReadableDateOrAmountAreListed() throws {
        let statement = try read("""
            Date,Details,Debit,Credit
            05/12/2026,Tea,40.00,
            45/12/2026,Odd day,10.00,
            06/12/2026,Odd amount,1O.00,
            07/12/2026,Both,5.00,6.00
            08/12/2026,Nothing,,
            """)
        #expect(statement.amounts == [-4_000])
        #expect(statement.problems.map(\.row) == [3, 4, 5])
        #expect(statement.problems.map(\.reason) == ["The date can't be read", "The amount can't be read", "It has both money out and money in"])
    }

    @Test func aTextOverSeveralRowsBelongsTogether() throws {
        let statement = try read("Date,Narration,Debit,Credit\n05/12/2026,UPI-TEA,40.00,\n,STALL-0001,,\n06/12/2026,Gift,,10.00\n")
        #expect(statement.texts == ["UPI-TEA STALL-0001", "Gift"])
    }

    // MARK: Balance

    @Test func newestFirstIsTurnedAround() throws {
        let statement = try read("""
            Date,Details,Debit,Credit,Balance
            06/12/2026,Second,20.00,,30.00
            06/12/2026,First,50.00,,50.00
            05/12/2026,Gift,,100.00,100.00
            """)
        #expect(statement.texts == ["Gift", "First", "Second"])
        #expect(statement.lastBalance == Money(rupees: 30) && statement.gaps == 0)
    }

    @Test func theBalanceShowsWhichColumnIsMoneyOut() throws {
        let statement = try read("Date,Details,Amount,Balance\n05/12/2026,Start,100,1000\n06/12/2026,Tea,40,960\n07/12/2026,Cake,60,900\n")
        #expect(statement.amounts == [-10_000, -4_000, -6_000])
    }

    @Test func aBalanceThatJumpsMeansMissingRows() throws {
        let statement = try read("Date,Details,Debit,Credit,Balance\n05/12/2026,A,10,,90\n06/12/2026,B,10,,80\n09/12/2026,C,10,,50\n10/12/2026,D,10,,40\n")
        #expect(statement.gaps == 1)
        #expect(statement.amounts == [-1_000, -1_000, -1_000, -1_000])
    }

    @Test func anOverdrawnBalanceIsBelowZero() throws {
        let statement = try read("Date,Details,Debit,Credit,Balance\n05/12/2026,A,100,,50.00 Cr\n06/12/2026,B,80,,30.00 Dr\n")
        #expect(statement.lastBalance == Money(rupees: -30) && statement.gaps == 0)
    }

    @Test func aCardsBalanceIsNotUsed() throws {
        let statement = try read("Date,Details,Debit,Credit,Balance\n05/12/2026,A,100,,100\n06/12/2026,B,80,,180\n", isDebt: true)
        #expect(statement.amounts == [-10_000, -8_000])
        #expect(statement.lastBalance == nil && statement.gaps == 0)
    }

    // MARK: Columns

    @Test func columnsChosenByHand() throws {
        let file = try StatementFile(data: Data("Wann,Was,Raus,Rein\n05/12/2026,Tee,40.00,\n06/12/2026,Lohn,,900.00\n".utf8))
        var columns = file.columns(isDebt: false)
        #expect(!columns.isClear)
        #expect(file.titles == ["Wann", "Was", "Raus", "Rein"])
        #expect(file.sample.map(\.first) == ["05/12/2026", "06/12/2026"])
        // Dates can be told without a title.
        #expect(columns.date == 0)
        (columns.text, columns.out, columns.in) = (1, 2, 3)
        #expect(columns.isClear)
        #expect(try file.statement(columns, isDebt: false).amounts == [-4_000, 90_000])
    }

    @Test func titlesWithOtherWordsDoNotFoolIt() throws {
        let statement = try read("""
            Credit Card No.,Reward Points Credit,Value Date,Transaction Date,Particulars,Debit Amount,Credit Amount,Closing Balance
            0042,5,07/12/2026,05/12/2026,Tea,40.00,,60.00
            """)
        #expect(statement.days == [Day(2026, 12, 5)])
        #expect(statement.amounts == [-4_000])
    }

    @Test func aTitleRowOnEveryPageIsSkipped() throws {
        let page = "Date,Details,Debit,Credit\n05/12/2026,Tea,40.00,\n"
        #expect(try read(page + page).amounts == [-4_000, -4_000])
    }

    @Test func aLongFileIsQuick() throws {
        let row = "05/12/2026,UPI-SHOP-0001,0001,05/12/2026,\"1,200.00\",,\n"
        let text = "Date,Narration,Chq./Ref.No.,Value Dt,Withdrawal Amt.,Deposit Amt.,Closing Balance\n" + String(repeating: row, count: 5_000)
        let start = ContinuousClock.now
        #expect(try read(text).rows.count == 5_000)
        #expect(ContinuousClock.now - start < .seconds(3))
    }
}
