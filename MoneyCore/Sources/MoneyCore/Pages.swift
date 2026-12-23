/// A heading with lines below it, to be spread over pages.
public struct PageSection: Sendable {
    public enum Piece: Hashable, Sendable {
        /// The number of the section. It is repeated on each page the section goes on to.
        case heading(Int, isContinued: Bool = false)
        /// The number of the section, and of the line in it.
        case line(Int, Int)
    }

    public var heading: Double
    public var lines: [Double]
    /// Space above the heading, except at the top of a page.
    public var gap: Double
    public var startsPage: Bool
    /// Moves to the next page rather than being split, when a page is long enough for it.
    public var staysWhole: Bool

    public init(heading: Double, lines: [Double], gap: Double = 0, startsPage: Bool = false, staysWhole: Bool = false) {
        self.heading = heading
        self.lines = lines
        self.gap = gap
        self.startsPage = startsPage
        self.staysWhole = staysWhole
    }

    /// What goes on each page, in order. A heading always has its first line below it.
    public static func pages(_ sections: [PageSection], height: Double) -> [[Piece]] {
        var pages: [[Piece]] = [[]], used = 0.0
        func turn() {
            if pages.last?.isEmpty == false { pages.append([]) }
            used = 0
        }
        for (index, section) in sections.enumerated() {
            let whole = section.heading + section.lines.reduce(0, +)
            let needed = section.staysWhole && whole <= height ? whole : section.heading + (section.lines.first ?? 0)
            if section.startsPage || used + section.gap + needed > height { turn() }
            used += (pages.last?.isEmpty == false ? section.gap : 0) + section.heading
            pages[pages.count - 1].append(.heading(index))
            for (number, line) in section.lines.enumerated() {
                if number > 0, used + line > height {
                    turn()
                    pages[pages.count - 1].append(.heading(index, isContinued: true))
                    used = section.heading
                }
                pages[pages.count - 1].append(.line(index, number))
                used += line
            }
        }
        return pages.filter { !$0.isEmpty }
    }
}
