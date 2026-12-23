import Foundation
import MoneyCore
import Testing

@Suite struct EmojiTests {
    @Test(arguments: [
        ("🍔", "🍔"), ("a🍔", "🍔"), ("🍔🛒", "🛒"),
        // One emoji made of several parts stays whole.
        ("👨‍👩‍👧", "👨‍👩‍👧"), ("👍🏽", "👍🏽"), ("🇮🇳", "🇮🇳"), ("❤️", "❤️"), ("1️⃣", "1️⃣"), ("☝🏽", "☝🏽"), ("🏋️‍♀️", "🏋️‍♀️"),
        // Letters, digits and signs aren't emoji.
        ("a", nil), ("7", nil), ("#", nil), ("₹", nil), ("", nil), ("é", nil), ("अ", nil),
    ] as [(String, String?)])
    func findsTheNewest(text: String, emoji: String?) {
        #expect(Emoji.last(in: text) == emoji)
    }

    @Test(arguments: [
        ("🏠 Home", "🏠", "Home"), ("🏠Home", "🏠", "Home"), ("  Home ", "", "Home"), ("Home 🏠", "", "Home 🏠"),
        ("🏠", "🏠", ""), ("7 Eleven", "", "7 Eleven"),
        // Other apps leave out the invisible mark that asks for a picture.
        ("\u{1F5BC} Culture", "\u{1F5BC}\u{FE0F}", "Culture"),
    ])
    func splitsOneTypedBeforeTheName(text: String, emoji: String, name: String) {
        let parts = Emoji.split(text)
        #expect(parts.emoji == emoji && parts.name == name)
    }
}

@Suite struct EmojiCatalogTests {
    @Test func everyChoiceIsOneEmojiListedOnce() {
        let all = EmojiCatalog.groups.flatMap(\.emoji)
        for emoji in all { #expect(Emoji.last(in: emoji) == emoji, "\(emoji)") }
        #expect(Set(all).count == all.count)
        #expect(all.count > 350)
    }

    @Test(arguments: [
        ("petrol", "⛽️"), ("Car", "🚗"), ("gym", "🏋️"), ("groceries", "🛒"), ("rent", "🔑"), ("pizza", "🍕"), ("dog", "🐶"), ("pet", "🐶"),
        ("electricity bill", "💡"), ("medi", "💊"), ("mango", "🥭"), ("  Haircut ", "💇"), ("salary", "💰"),
    ])
    func everydayWordsFindIt(text: String, emoji: String) {
        #expect(EmojiCatalog.search(text).first == emoji)
    }

    @Test func anyTypedEmojiCanBeUsed() {
        #expect(EmojiCatalog.search("🦖") == ["🦖"])
        #expect(EmojiCatalog.search("🇮🇳") == ["🇮🇳"])
        #expect(EmojiCatalog.search("").isEmpty)
        #expect(EmojiCatalog.search("zzzz").isEmpty)
    }
}

@Suite struct CategoryTreeTests {
    let food = MoneyCategory(name: "Food", emoji: "🍔")
    let home = MoneyCategory(name: "Home")
    let salary = MoneyCategory(name: "Salary", emoji: "💰", kind: .income)

    @Test func keepsOrderAndSplitsKinds() {
        let tree = CategoryTree([home, salary, food])
        #expect(tree.main(.expense) == [home, food])
        #expect(tree.main(.income) == [salary])
    }

    @Test func subcategoryWithoutEmojiShowsItsParents() {
        let groceries = MoneyCategory(name: "Groceries", emoji: "🛒", parentID: food.id)
        let snacks = MoneyCategory(name: "Snacks", parentID: food.id)
        let tree = CategoryTree([food, home, groceries, snacks])
        #expect(tree.subcategories(of: food.id) == [groceries, snacks])
        #expect(tree.emoji(for: groceries) == "🛒")
        #expect(tree.emoji(for: snacks) == "🍔")
        #expect(tree.emoji(for: home) == nil)
    }

    @Test func starterSetIsUsable() {
        let starters = MoneyCategory.starters()
        let tree = CategoryTree(starters)
        #expect(!tree.main(.expense).isEmpty && !tree.main(.income).isEmpty)
        for category in starters {
            #expect(Emoji.last(in: category.emoji) == category.emoji, "\(category.name)")
            let siblings = starters.filter { $0.parentID == category.parentID && $0.kind == category.kind && $0.name == category.name }
            #expect(siblings.count == 1, "\(category.name)")
            if let parentID = category.parentID {
                #expect(tree[parentID]?.parentID == nil && tree[parentID]?.kind == category.kind, "\(category.name)")
            }
        }
        #expect(starters.first { $0.name == "Rent" }?.breaksStreak == false)
        #expect(starters.first { $0.name == "Eating out" }?.breaksStreak == true)
    }
}
