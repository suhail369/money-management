import Foundation

public enum StatementError: LocalizedError, Equatable {
    case pdf, oldExcel, notReadable, damaged, noTable, nothingInside, columnsUnclear

    public var errorDescription: String? {
        switch self {
        case .pdf: "The app can't read a PDF. If your bank also offers this statement as Excel or CSV, choose that file."
        case .oldExcel: "This is an older or locked Excel file. Open it in Numbers, export it as Excel, then choose that file."
        case .notReadable: "The app can't read this file. Choose a statement saved as CSV or Excel."
        case .damaged: "This file is damaged. Download it from your bank again."
        case .noTable: "There is no table with dates and amounts in this file."
        case .nothingInside: "There are no payments in this file."
        case .columnsUnclear: "Choose which column is which first."
        }
    }
}

/// The rows of a file as plain text, whatever kind of file it is. Banks often give a file the wrong ending, so only its content counts.
struct StatementTable: Sendable {
    struct Row: Sendable {
        let number: Int
        let cells: [String]
        subscript(_ column: Int?) -> String { column.flatMap { cells.indices.contains($0) ? cells[$0] : nil } ?? "" }
    }

    let rows: [Row]

    /// Every way to read this file. Text can be split by different signs, and only looking for dates and amounts tells which is right.
    static func readings(_ data: Data) throws -> [StatementTable] {
        if data.starts(with: Data("PK".utf8)) {
            guard let rows = try? Spreadsheet.rows(data) else { throw StatementError.damaged }
            return [StatementTable(rows: rows.map(Row.init))]
        }
        if data.starts(with: Data("%PDF".utf8)) { throw StatementError.pdf }
        if data.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) { throw StatementError.oldExcel }
        guard let text = text(data) else { throw StatementError.notReadable }
        if text.first(where: { !$0.isWhitespace }) == "<" { return [StatementTable(texts: MarkedTable.rows(text))] }
        let bytes = Array(text.utf8)
        return [",", "\t", ";", "~|~", "|"].map { StatementTable(texts: split(bytes, by: Array($0.utf8))) }
    }

    private init(rows: [Row]) { self.rows = rows }

    private init(texts: [[String]]) {
        rows = texts.enumerated().map { Row(number: $0.offset + 1, cells: $0.element.map(\.onOneLine)) }
    }

    // MARK: Text

    private static func text(_ data: Data) -> String? {
        let bytes = [UInt8](data)
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16) }
        // Western text in two bytes has a zero in every second one.
        let start = bytes.prefix(400), zeros = [0, 1].map { side in start.enumerated().count { $0.offset % 2 == side && $0.element == 0 } }
        if start.count >= 8, let side = [0, 1].first(where: { zeros[$0] * 3 > start.count && zeros[1 - $0] == 0 }) {
            return String(data: data, encoding: side == 1 ? .utf16LittleEndian : .utf16BigEndian)
        }
        guard !bytes.contains(0) else { return nil }
        let content = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
        return String(data: content, encoding: .utf8) ?? String(data: content, encoding: .windowsCP1252) ?? String(data: content, encoding: .isoLatin1)
    }

    /// Splits lines into cells. A cell in quotes can hold the sign itself, line breaks, and quotes written twice.
    private static func split(_ bytes: [UInt8], by sign: [UInt8]) -> [[String]] {
        let quote = UInt8(ascii: "\""), space = UInt8(ascii: " "), newline = UInt8(ascii: "\n"), back = UInt8(ascii: "\r")
        func isSign(_ index: Int) -> Bool { index + sign.count <= bytes.count && bytes[index] == sign[0] && bytes[index..<index + sign.count].elementsEqual(sign) }
        func isEnd(_ index: Int) -> Bool { index >= bytes.count || bytes[index] == newline || bytes[index] == back || isSign(index) }

        /// The text in quotes and where it ends, or nil when it only happens to start with a quote.
        func quoted(from start: Int) -> (text: [UInt8], end: Int)? {
            var text: [UInt8] = [], index = start
            // No real cell is this long, so a quote that never closes can't swallow the rest of the file.
            while index < min(bytes.count, start + 5_000) {
                if bytes[index] == quote {
                    if index + 1 < bytes.count, bytes[index + 1] == quote {
                        index += 1
                    } else {
                        var end = index + 1
                        while end < bytes.count, bytes[end] == space { end += 1 }
                        if isEnd(end) { return (text, end) }
                    }
                }
                text.append(bytes[index])
                index += 1
            }
            return nil
        }

        var rows: [[String]] = [], row: [String] = [], index = 0
        while index < bytes.count {
            var start = index
            while start < bytes.count, bytes[start] == space { start += 1 }
            // Excel writes ="0042" to keep the zeros.
            if start + 1 < bytes.count, bytes[start] == UInt8(ascii: "="), bytes[start + 1] == quote { start += 1 }
            if start < bytes.count, bytes[start] == quote, let cell = quoted(from: start + 1) {
                row.append(String(decoding: cell.text, as: UTF8.self))
                index = cell.end
            } else {
                let first = index
                while !isEnd(index) { index += 1 }
                row.append(String(decoding: bytes[first..<index], as: UTF8.self))
            }
            if index < bytes.count, isSign(index) {
                index += sign.count
                if index < bytes.count { continue }
                row.append("")
            }
            rows.append(row)
            row = []
            if index + 1 < bytes.count, bytes[index] == back, bytes[index + 1] == newline { index += 1 }
            index += 1
        }
        return rows
    }
}

extension StatementTable.Row {
    init(_ row: Spreadsheet.Row) {
        let cells = Dictionary(row.cells.map { (Self.column($0.key), $0.value.onOneLine) }, uniquingKeysWith: { a, _ in a })
        self.init(number: row.number, cells: (0..<(cells.keys.max() ?? -1) + 1).map { cells[$0] ?? "" })
    }

    /// `A` is 0 and `AA` is 26.
    private static func column(_ letters: String) -> Int { letters.unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1 }
}

extension String {
    /// Without line breaks, and with single spaces only.
    var onOneLine: String { split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}

/// Tables written with tags: a web page, or an Excel file saved as XML. Reads the tags one by one, because banks often leave out closing ones.
private enum MarkedTable {
    static func rows(_ text: String) -> [[String]] {
        let bytes = Array(text.utf8), open = UInt8(ascii: "<"), close = UInt8(ascii: ">")
        var rows: [[String]] = [], row: [String]?, cell: [UInt8]?, extra = 0, index = 0

        func endCell() {
            guard let content = cell else { return }
            row = (row ?? []) + [plain(String(decoding: content, as: UTF8.self))] + Array(repeating: "", count: extra)
            (cell, extra) = (nil, 0)
        }
        func endRow() {
            endCell()
            if let done = row { rows.append(done) }
            row = nil
        }
        func skip(past end: String) {
            let end = Array(end.utf8)
            while index < bytes.count, !(index + end.count <= bytes.count && bytes[index..<index + end.count].elementsEqual(end)) { index += 1 }
            index += end.count
        }

        while index < bytes.count {
            guard bytes[index] == open else {
                cell?.append(bytes[index])
                index += 1
                continue
            }
            if bytes[index...].starts(with: Array("<!--".utf8)) {
                skip(past: "-->")
                continue
            }
            let start = index + 1
            while index < bytes.count, bytes[index] != close { index += 1 }
            let tag = String(decoding: bytes[min(start, index)..<index], as: UTF8.self).lowercased()
            index += 1
            let name = tag.prefix { !$0.isWhitespace }.split(separator: ":").last.map(String.init) ?? "", isClosing = tag.hasPrefix("/")
            switch name.trimmingCharacters(in: ["/"]) {
            case "style" where !isClosing: skip(past: "</style>")
            case "script" where !isClosing: skip(past: "</script>")
            case "tr", "row":
                endRow()
                if !isClosing { row = [] }
            case "td", "th", "cell":
                endCell()
                guard !isClosing else { break }
                // Excel leaves out empty cells and says where the next one is.
                if let place = number("index", in: tag), let count = row?.count, place - 1 > count, place < 1_000 { row! += Array(repeating: "", count: place - 1 - count) }
                (cell, extra) = ([], min(max((number("colspan", in: tag) ?? 1) - 1, 0), 100))
            case "table" where isClosing: endRow()
            case "br", "p", "div": cell?.append(UInt8(ascii: " "))
            default: break
            }
        }
        endRow()
        return rows
    }

    private static func number(_ name: String, in tag: String) -> Int? {
        guard let place = tag.range(of: name + "=") else { return nil }
        return Int(tag[place.upperBound...].drop { "\"'".contains($0) }.prefix { $0.isNumber })
    }

    /// Turns `&amp;` and such back into what they stand for.
    private static func plain(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " "]
        return text.replacing(/&(#x[0-9a-fA-F]{1,6}|#[0-9]{1,7}|[a-z]{2,4});/) { match in
            let code = String(match.1)
            if let known = named[code] { return known }
            let value = code.hasPrefix("#x") ? UInt32(code.dropFirst(2), radix: 16) : UInt32(code.dropFirst())
            return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? String(match.0)
        }
    }
}
