import Foundation

/// Every entry in a table for other programs, and each account as it is today.
public struct LedgerExport: Sendable {
    private let entries: Sheet
    private let accounts: Sheet
    private let plans: Sheet

    public init(ledger: Ledger, categories: CategoryTree, today: Day) {
        func owner(_ account: Account?) -> Sheet.Cell { .text(account.map { $0.owner == .mine ? "Me" : "Family" } ?? "") }

        entries = Sheet(name: "Entries", columns: [
            ("Date", 12), ("Type", 10), ("Amount", 14), ("Fee", 10), ("Account", 20), ("To account", 20), ("Belongs to", 11),
            ("Category", 18), ("Sub-category", 18), ("Note", 32), ("Description", 40), ("EMI", 10),
            ("Original amount", 16), ("Original currency", 16),
        ], rows: ledger.entries.sorted { ($0.day, $0.createdAt) > ($1.day, $1.createdAt) }.map { entry in
            let account = ledger.account(entry.accountID), category = entry.categoryID.flatMap { categories[$0] }
            let parent = category?.parentID.flatMap { categories[$0] }
            return [
                .day(entry.day), .text(entry.kind.title), .money(entry.amount), entry.fee == .zero ? .empty : .money(entry.fee),
                .text(account?.name ?? ""), .text(ledger.account(entry.toAccountID)?.name ?? ""), owner(account),
                .text((parent ?? category)?.name ?? ""), .text(parent == nil ? "" : category?.name ?? ""), .text(entry.note), .text(entry.details),
                entry.emi.flatMap { link in ledger.plan(link.planID).map { .text("\(link.number) of \($0.count)") } } ?? .empty,
                entry.original.map { .foreign($0) } ?? .empty, .text(entry.original?.code ?? ""),
            ]
        })

        accounts = Sheet(name: "Accounts", columns: [
            ("Account", 24), ("Type", 14), ("Belongs to", 11), ("Balance", 14), ("Limit shared with", 20), ("Card limit", 14), ("Limit left", 14), ("Last confirmed", 15),
            ("Statement day", 14), ("Due day", 10),
        ], rows: ledger.accounts.map { account in
            let line = account.group == .creditCard ? ledger.creditLine(account.limitGroupID.map { .limitGroup($0) } ?? .account(account.id), on: today) : nil
            return [
                .text(account.name), .text(account.group.title), owner(account), .money(ledger.balance(of: account.id, on: today)),
                .text(ledger.groups.first { $0.id == account.limitGroupID }?.name ?? ""), .money(line?.limit), .money(line?.left),
                ledger.decidingCheckpoint(for: account.id).map { .day($0.day) } ?? .empty,
                account.billDays.map { .number($0.statement) } ?? .empty, account.billDays.map { .number($0.due) } ?? .empty,
            ]
        })

        plans = Sheet(name: "EMI", columns: [
            ("Bought", 12), ("Note", 32), ("Card", 20), ("Belongs to", 11), ("Category", 24), ("Price", 14), ("Each month", 14), ("Months", 9),
            ("First instalment", 16), ("Interest", 12), ("Instalments so far", 18), ("Still to come", 14),
        ], rows: ledger.plans.sorted { ($0.purchaseDay, $0.createdAt) > ($1.purchaseDay, $1.createdAt) }.map { plan in
            let card = ledger.account(plan.cardID), left = plan.instalments(after: today)
            return [
                .day(plan.purchaseDay), .text(plan.note), .text(card?.name ?? ""), owner(card),
                .text(plan.categoryID.flatMap { categories[$0] }.map(categories.fullName) ?? ""), .money(plan.purchasePrice), .money(plan.instalmentAmount),
                .number(plan.count), .day(plan.firstDay), .money(plan.interest), .number(plan.count - left.count), .money(left.map(\.amount).sum()),
            ]
        })
    }

    /// Only the entries, because a CSV file holds one table.
    public var csv: Data { entries.csv }

    public func excel() throws -> Data { try Workbook.file([entries, accounts] + (plans.rows.isEmpty ? [] : [plans])) }
}

private struct Sheet: Sendable {
    enum Cell: Sendable {
        case empty, text(String), money(Money), foreign(ForeignAmount), day(Day), number(Int)

        static func money(_ amount: Money?) -> Cell { amount.map { .money($0) } ?? .empty }
    }

    let name: String
    let columns: [(title: String, width: Int)]
    let rows: [[Cell]]

    var csv: Data {
        // The mark at the start tells Excel the file is UTF-8, so emoji and Indian scripts survive.
        var text = "\u{FEFF}" + columns.map(\.title).joined(separator: ",") + "\r\n"
        for row in rows { text += row.map(Self.csv).joined(separator: ",") + "\r\n" }
        return Data(text.utf8)
    }

    private static func csv(_ cell: Cell) -> String {
        switch cell {
        case .empty: return ""
        case .money(let amount): return amount.plainText
        case .foreign(let amount): return amount.plainText
        case .day(let day): return day.isoText
        case .number(let number): return "\(number)"
        case .text(var text):
            // Spreadsheets run text that starts like this as a formula.
            if let first = text.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first) { text = "'" + text }
            guard text.unicodeScalars.contains(where: { ",\"\r\n".unicodeScalars.contains($0) }) else { return text }
            return "\"\(text.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
    }
}

extension Money {
    /// Such as `-1250.50`, for programs.
    var plainText: String {
        let size = paise.magnitude, fraction = size % 100
        return "\(isNegative ? "-" : "")\(size / 100).\(fraction < 10 ? "0" : "")\(fraction)"
    }
}

/// An Excel file, which is a zip of small XML files.
private enum Workbook {
    private static let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let package = "http://schemas.openxmlformats.org/package/2006"
    private static let contentType = "application/vnd.openxmlformats-officedocument.spreadsheetml"
    /// Places in the list of cell formats below.
    private enum Style { static let title = 1, day = 2, money = 3 }

    static func file(_ sheets: [Sheet]) throws -> Data {
        let numbers = 1...sheets.count
        let parts = [
            ("[Content_Types].xml", """
                <Types xmlns="\(package)/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
                <Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="\(contentType).sheet.main+xml"/>\
                <Override PartName="/xl/styles.xml" ContentType="\(contentType).styles+xml"/>\
                \(numbers.map { #"<Override PartName="/xl/worksheets/sheet\#($0).xml" ContentType="\#(contentType).worksheet+xml"/>"# }.joined())</Types>
                """),
            ("_rels/.rels", """
                <Relationships xmlns="\(package)/relationships"><Relationship Id="rId1" Type="\(office)/officeDocument" Target="xl/workbook.xml"/></Relationships>
                """),
            ("xl/workbook.xml", """
                <workbook xmlns="\(main)" xmlns:r="\(office)"><sheets>\
                \(zip(numbers, sheets).map { #"<sheet name="\#(escaped($1.name))" sheetId="\#($0)" r:id="rId\#($0)"/>"# }.joined())</sheets></workbook>
                """),
            ("xl/_rels/workbook.xml.rels", """
                <Relationships xmlns="\(package)/relationships">\
                \(numbers.map { #"<Relationship Id="rId\#($0)" Type="\#(office)/worksheet" Target="worksheets/sheet\#($0).xml"/>"# }.joined())\
                <Relationship Id="rId\(sheets.count + 1)" Type="\(office)/styles" Target="styles.xml"/></Relationships>
                """),
            ("xl/styles.xml", """
                <styleSheet xmlns="\(main)"><numFmts count="1"><numFmt numFmtId="164" formatCode="dd\\ mmm\\ yyyy"/></numFmts>\
                <fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>\
                <fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>\
                <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>\
                <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>\
                <cellXfs count="4"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>\
                <xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>\
                <xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>\
                <xf numFmtId="4" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs></styleSheet>
                """),
        ] + zip(numbers, sheets).map { ("xl/worksheets/sheet\($0).xml", xml($1)) }
        return try Packing.zip(parts.map { ($0.0, Data(("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" + $0.1).utf8)) })
    }

    private static func xml(_ sheet: Sheet) -> String {
        let letters = sheet.columns.indices.map { String(UnicodeScalar(UInt8(65 + $0))) }
        var xml = """
            <worksheet xmlns="\(main)"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>\
            </sheetView></sheetViews><cols>\
            \(sheet.columns.enumerated().map { #"<col min="\#($0 + 1)" max="\#($0 + 1)" width="\#($1.width)" customWidth="1"/>"# }.joined())</cols><sheetData>
            """
        let header = zip(letters, sheet.columns).map { text($1.title, at: "\($0)1", style: Style.title) }.joined()
        xml += "<row r=\"1\">\(header)</row>"
        for (index, row) in sheet.rows.enumerated() {
            xml += "<row r=\"\(index + 2)\">"
            for (letter, cell) in zip(letters, row) { xml += self.cell(cell, at: "\(letter)\(index + 2)") }
            xml += "</row>"
        }
        return xml + "</sheetData><autoFilter ref=\"A1:\(letters.last ?? "A")\(sheet.rows.count + 1)\"/></worksheet>"
    }

    private static func cell(_ cell: Sheet.Cell, at place: String) -> String {
        switch cell {
        case .empty: return ""
        case .text(let content): return content.isEmpty ? "" : text(content, at: place, style: 0)
        case .number(let number): return "<c r=\"\(place)\"><v>\(number)</v></c>"
        case .money(let amount): return "<c r=\"\(place)\" s=\"\(Style.money)\"><v>\(amount.plainText)</v></c>"
        case .foreign(let amount): return "<c r=\"\(place)\" s=\"\(Style.money)\"><v>\(amount.plainText)</v></c>"
        case .day(let day):
            // Excel counts days from here, but gets the first two months of 1900 wrong.
            let number = Day(1899, 12, 30).days(until: day)
            return number > 60 ? "<c r=\"\(place)\" s=\"\(Style.day)\"><v>\(number)</v></c>" : text(day.isoText, at: place, style: 0)
        }
    }

    /// Marked as text, so it is never run as a formula.
    private static func text(_ content: String, at place: String, style: Int) -> String {
        "<c r=\"\(place)\" s=\"\(style)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escaped(fitted(content)))</t></is></c>"
    }

    /// Excel refuses the whole file when one cell is longer than this.
    private static func fitted(_ text: String) -> String {
        let limit = 32_767
        guard text.utf16.count > limit else { return text }
        // Cutting an emoji in half isn't possible, so then it goes.
        return String(text.utf16.prefix(limit)) ?? String(text.utf16.prefix(limit - 1)) ?? ""
    }

    private static func escaped(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "\t", "\n": result.unicodeScalars.append(scalar)
            // Not allowed in XML.
            case "\u{0}"..."\u{1F}", "\u{FFFE}", "\u{FFFF}": break
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}
