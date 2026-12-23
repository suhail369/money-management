import Foundation

/// Reads the first sheet of an Excel file, which is a zip of small XML files.
enum Spreadsheet {
    struct Row: Equatable, Sendable {
        let number: Int
        /// By column letter. Numbers and dates are as Excel stores them, and empty cells are left out.
        let cells: [String: String]
    }

    /// Without any sheet there are no rows.
    static func rows(_ file: Data) throws -> [Row] {
        let files = try Packing.unzip(file)
        guard let sheet = files["xl/worksheets/sheet1.xml"] else { return [] }
        let texts = TextReader(), reader = SheetReader()
        if let shared = files["xl/sharedStrings.xml"] { try texts.read(shared) }
        reader.texts = texts.all
        try reader.read(sheet)
        return reader.rows
    }
}

private class XMLReader: NSObject, XMLParserDelegate {
    /// What is between the tags, while `isReading`.
    var text = ""
    var isReading = false

    func read(_ xml: Data) throws {
        let parser = XMLParser(data: xml)
        parser.delegate = self
        parser.shouldProcessNamespaces = true
        guard parser.parse() else { throw PackingError.damaged }
    }

    func parser(_ parser: XMLParser, foundCharacters characters: String) { if isReading { text += characters } }
}

/// Excel keeps each different text once, and cells point to it.
private final class TextReader: XMLReader {
    private(set) var all: [String] = []
    /// Inside a reading aid for Japanese, which isn't part of the text.
    private var isAid = false

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        switch name {
        case "si": text = ""
        case "rPh": isAid = true
        case "t": isReading = !isAid
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "si": all.append(text)
        case "rPh": isAid = false
        case "t": isReading = false
        default: break
        }
    }
}

private final class SheetReader: XMLReader {
    var texts: [String] = []
    private(set) var rows: [Spreadsheet.Row] = []
    private var number = 0
    private var cells: [String: String] = [:]
    private var column = ""
    private var isShared = false

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        switch name {
        case "row":
            number = attributes["r"].flatMap(Int.init) ?? number + 1
            cells = [:]
        case "c":
            column = attributes["r"].map { String($0.prefix { $0.isLetter }) } ?? ""
            isShared = attributes["t"] == "s"
            text = ""
        case "v", "t": isReading = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "v", "t": isReading = false
        case "c":
            if isShared {
                guard let index = Int(text), texts.indices.contains(index) else { return parser.abortParsing() }
                text = texts[index]
            }
            if !text.isEmpty { cells[column] = text }
        case "row": rows.append(Spreadsheet.Row(number: number, cells: cells))
        default: break
        }
    }
}
