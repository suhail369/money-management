import Foundation

/// Text reduced to plain letters for comparing, each remembering the character it came from.
/// Vowel signs stay separate letters, so typing a bare consonant finds words such as "किराना".
struct Folded: Hashable, Sendable {
    let text: String
    private(set) var letters: [Unicode.Scalar] = []
    private var owners: [String.Index] = []

    init(_ text: String) {
        self.text = text
        for index in text.indices {
            for letter in Self.plain(String(text[index])) {
                letters.append(letter)
                owners.append(index)
            }
        }
    }

    /// Without capitals and accents, and with straight apostrophes, because the iPhone types curly ones.
    static func plain(_ text: String) -> [Unicode.Scalar] {
        text.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars.compactMap { letter in
            switch letter.value {
            case 0x300...0x36F: nil
            case 0x2018, 0x2019: "'"
            default: letter
            }
        }
    }

    /// Every place with these letters, on whole characters.
    func matches(of query: [Unicode.Scalar]) -> [Range<String.Index>] {
        guard !query.isEmpty else { return [] }
        var result: [Range<String.Index>] = []
        var start = 0
        while start + query.count <= letters.count {
            if letters[start..<start + query.count].elementsEqual(query) {
                let range = owners[start]..<text.index(after: owners[start + query.count - 1])
                if let last = result.last, last.upperBound > range.lowerBound {
                    result[result.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
                } else {
                    result.append(range)
                }
                start += query.count
            } else {
                start += 1
            }
        }
        return result
    }
}
