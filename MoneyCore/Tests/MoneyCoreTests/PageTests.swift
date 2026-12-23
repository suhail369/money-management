import Testing
@testable import MoneyCore

@Suite struct PageTests {
    typealias Section = PageSection
    typealias Piece = PageSection.Piece

    func pages(_ sections: [Section], height: Double = 100) -> [[Piece]] { PageSection.pages(sections, height: height) }

    func lines(_ pages: [[Piece]]) -> [Piece] { pages.flatMap(\.self).filter { if case .line = $0 { true } else { false } } }

    @Test func fillsAPageBeforeStartingTheNext() {
        let result = pages([Section(heading: 20, lines: [20, 20]), Section(heading: 20, lines: [20, 20])])
        #expect(result == [[.heading(0), .line(0, 0), .line(0, 1), .heading(1), .line(1, 0)], [.heading(1, isContinued: true), .line(1, 1)]])
    }

    @Test func aHeadingNeverStandsAloneAtTheEndOfAPage() {
        let result = pages([Section(heading: 20, lines: [60]), Section(heading: 10, lines: [15])])
        #expect(result == [[.heading(0), .line(0, 0)], [.heading(1), .line(1, 0)]])
    }

    @Test func aDayLongerThanAPageRepeatsItsHeadingAndLosesNothing() {
        let result = pages([Section(heading: 10, lines: Array(repeating: 10, count: 35))])
        #expect(result.count == 4)
        #expect(result.map(\.first) == [.heading(0), .heading(0, isContinued: true), .heading(0, isContinued: true), .heading(0, isContinued: true)])
        #expect(lines(result) == (0..<35).map { .line(0, $0) })
    }

    @Test func neverOverfillsAPageOrLosesALine() {
        // Many different heights, the same on every run.
        var seed = 7
        func next(_ range: ClosedRange<Int>) -> Double { seed = (seed * 1_103 + 377) % 65_537; return Double(range.lowerBound + seed % (range.upperBound - range.lowerBound + 1)) }
        let sections = (0..<200).map { index in
            Section(heading: next(8...20), lines: (0..<Int(next(0...9))).map { _ in next(10...34) }, gap: next(0...12), startsPage: index % 41 == 40, staysWhole: index % 5 == 0)
        }
        let result = pages(sections)
        #expect(lines(result) == sections.indices.flatMap { section in sections[section].lines.indices.map { .line(section, $0) } })
        for page in result {
            var used = 0.0
            for (index, piece) in page.enumerated() {
                switch piece {
                case .heading(let section, _): used += sections[section].heading + (index == 0 ? 0 : sections[section].gap)
                case .line(let section, let line): used += sections[section].lines[line]
                }
            }
            #expect(!page.isEmpty && used <= 100)
        }
    }

    @Test func theSpaceAboveAHeadingIsDroppedAtTheTopOfAPage() {
        #expect(pages([Section(heading: 10, lines: [40], gap: 10), Section(heading: 10, lines: [40], gap: 0)]).count == 1)
        #expect(pages([Section(heading: 10, lines: [40]), Section(heading: 10, lines: [40], gap: 1)]).count == 2)
    }

    @Test func canStartOnANewPage() {
        #expect(pages([Section(heading: 10, lines: [10]), Section(heading: 10, lines: [10], startsPage: true)]) == [[.heading(0), .line(0, 0)], [.heading(1), .line(1, 0)]])
        // Nothing comes before it, so there is no empty page.
        #expect(pages([Section(heading: 10, lines: [10], startsPage: true)]).count == 1)
    }

    @Test func aSectionThatStaysWholeMovesToTheNextPageWhenItFitsThere() {
        let whole = Section(heading: 10, lines: [20, 20, 20], staysWhole: true)
        #expect(pages([Section(heading: 10, lines: [40]), whole]) == [[.heading(0), .line(0, 0)], [.heading(1), .line(1, 0), .line(1, 1), .line(1, 2)]])
        // Longer than a page, it is split like any other.
        let long = Section(heading: 10, lines: Array(repeating: 20, count: 6), staysWhole: true)
        #expect(pages([Section(heading: 10, lines: [40]), long]).first?.count == 5)
    }

    @Test func aHeadingWithoutLinesIsKept() {
        #expect(pages([Section(heading: 30, lines: [])]) == [[.heading(0)]])
        #expect(pages([]).isEmpty)
    }

    @Test func aLineTooTallForAnyPageStillGetsOne() {
        #expect(lines(pages([Section(heading: 10, lines: [10, 500, 10])])).count == 3)
    }
}
