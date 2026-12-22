import Testing
@testable import MoneyCore

@Suite struct NoteTests {
    func index(_ notes: [(String, Int)]) -> NoteIndex {
        NoteIndex(uses: notes.map { NoteUse(text: $0.0, day: Day(2026, 12, $0.1)) })
    }

    func matched(_ s: NoteSuggestion) -> [String] { s.matches.map { String(s.text[$0]) } }

    @Test func startsThenWordsThenInside() {
        let i = index([("Game purchase", 1), ("Butter Chicken", 2), ("Chips", 3), ("Milk", 4)])
        #expect(i.suggestions(for: "ch").map(\.text) == ["Chips", "Butter Chicken", "Game purchase"])
    }

    @Test func tiesGoToMostUsedThenLatest() {
        let i = index([("Chips", 9), ("Chai", 1), ("Chai", 2), ("Cheese", 12)])
        #expect(i.suggestions(for: "ch").map(\.text) == ["Chai", "Cheese", "Chips"])
    }

    @Test func oneRowPerNoteWithItsUsualSpelling() {
        let i = index([("chai", 1), ("Chai", 2), ("Chai ", 3)])
        #expect(i.suggestions(for: "c").map(\.text) == ["Chai"])
    }

    @Test func nothingForBlankOrFinishedText() {
        let i = index([("Chai", 1)])
        #expect(i.suggestions(for: "  ").isEmpty)
        #expect(i.suggestions(for: "chai").isEmpty)
        #expect(i.suggestions(for: "xyz").isEmpty)
    }

    @Test func instalmentCountersAreDropped() {
        #expect(NoteIndex.clean("Refrigerator(5/6)") == "Refrigerator")
        #expect(NoteIndex.clean(" Phone (10/12) ") == "Phone")
        #expect(NoteIndex.clean("Room 1/2 (blue)") == "Room 1/2 (blue)")
        #expect(index([("Fridge(1/6)", 1), ("Fridge(2/6)", 2)]).suggestions(for: "fr").map(\.text) == ["Fridge"])
    }

    @Test func highlightsEveryMatchInAnyScript() throws {
        #expect(matched(try #require(index([("Chicken chaat", 1)]).suggestions(for: "CH").first)) == ["Ch", "ch"])
        #expect(matched(try #require(index([("🍕 Pizza", 1)]).suggestions(for: "piz").first)) == ["Piz"])
        #expect(matched(try #require(index([("Café bill", 1)]).suggestions(for: "cafe").first)) == ["Café"])
        #expect(matched(try #require(index([("किराना दुकान", 1)]).suggestions(for: "क").first)).first == "कि")
    }

    @Test func respectsTheLimit() {
        #expect(index((1...20).map { ("Chai \($0)", $0) }).suggestions(for: "ch", limit: 5).count == 5)
    }
}
