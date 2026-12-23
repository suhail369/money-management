import Foundation

public struct NoteUse: Hashable, Sendable {
    public let text: String
    public let day: Day

    public init(text: String, day: Day) {
        self.text = text
        self.day = day
    }
}

public struct NoteSuggestion: Hashable, Sendable {
    public let text: String
    /// Parts of `text` that match what was typed, on whole characters.
    public let matches: [Range<String.Index>]
}

/// Past notes, ready to suggest while typing. Suggests text only, never a category, account or amount.
public struct NoteIndex: Sendable {
    private struct Note: Sendable {
        let folded: Folded
        let uses: Int
        let lastUsed: Day
        var text: String { folded.text }
    }

    private let notes: [Note]

    public init(uses: [NoteUse]) {
        var spellings: [[Unicode.Scalar]: [String: (count: Int, last: Day)]] = [:]
        for use in uses {
            let text = Self.clean(use.text)
            guard !text.isEmpty else { continue }
            let key = Folded.plain(text)
            let old = spellings[key]?[text]
            spellings[key, default: [:]][text] = ((old?.count ?? 0) + 1, max(old?.last ?? use.day, use.day))
        }
        notes = spellings.values.map { variants in
            let usual = variants.max { ($0.value.count, $0.value.last, $0.key) < ($1.value.count, $1.value.last, $1.key) }!
            return Note(folded: Folded(usual.key), uses: variants.values.reduce(0) { $0 + $1.count },
                        lastUsed: variants.values.map(\.last).max()!)
        }
    }

    /// What was bought on EMI or repeats by itself counts once, not once each time.
    public init(entries: [LedgerEntry]) { self.init(uses: entries.filter { !$0.addsItself }.map { NoteUse(text: $0.note, day: $0.day) }) }

    /// Trims spaces and drops an instalment counter such as `(5/6)` from the end.
    public static func clean(_ note: String) -> String {
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        // Few notes end like that, and looking for it is slow.
        guard note.hasSuffix(")") else { return note }
        return note.replacing(/\s*\(\d{1,3}\/\d{1,3}\)$/, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The same for notes that only differ in capitals, accents or an instalment counter.
    static func key(_ note: String) -> String {
        var key = String.UnicodeScalarView()
        key.append(contentsOf: Folded.plain(clean(note)))
        return String(key)
    }

    public func suggestions(for typed: String, limit: Int = 6) -> [NoteSuggestion] {
        let query = Folded.plain(typed.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !query.isEmpty else { return [] }

        let found: [(note: Note, matches: [Range<String.Index>], rank: Int)] = notes.compactMap { note in
            guard note.folded.letters != query else { return nil }
            let matches = note.folded.matches(of: query)
            guard let first = matches.first else { return nil }
            let startsWord = matches.contains { $0.lowerBound == note.text.startIndex || !Self.isWordPart(note.text[note.text.index(before: $0.lowerBound)]) }
            return (note, matches, first.lowerBound == note.text.startIndex ? 0 : startsWord ? 1 : 2)
        }
        return found.sorted { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.note.uses != b.note.uses { return a.note.uses > b.note.uses }
            if a.note.lastUsed != b.note.lastUsed { return a.note.lastUsed > b.note.lastUsed }
            return a.note.text < b.note.text
        }
        .prefix(limit).map { NoteSuggestion(text: $0.note.text, matches: $0.matches) }
    }

    private static func isWordPart(_ c: Character) -> Bool { c.isLetter || c.isNumber }
}
