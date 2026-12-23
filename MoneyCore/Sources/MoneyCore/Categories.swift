import Foundation

public enum CategoryKind: String, Codable, CaseIterable, Sendable { case expense, income }

/// Something the user files spending or income under. One with a parent is a sub-category. There are only these two levels.
public struct MoneyCategory: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    /// One emoji, or empty.
    public var emoji: String
    public var kind: CategoryKind
    public var parentID: UUID?
    public var breaksStreak: Bool

    public init(id: UUID = UUID(), name: String, emoji: String = "", kind: CategoryKind = .expense, parentID: UUID? = nil, breaksStreak: Bool = true) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.kind = kind
        self.parentID = parentID
        self.breaksStreak = breaksStreak
    }
}

/// All categories in the user's order.
public struct CategoryTree: Equatable, Sendable {
    public let all: [MoneyCategory]
    private let byID: [UUID: MoneyCategory]

    public init(_ all: [MoneyCategory] = []) {
        self.all = all
        byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    public subscript(id: UUID) -> MoneyCategory? { byID[id] }

    public func main(_ kind: CategoryKind) -> [MoneyCategory] { all.filter { $0.parentID == nil && $0.kind == kind } }

    public func subcategories(of id: UUID) -> [MoneyCategory] { all.filter { $0.parentID == id } }

    /// Its own emoji, or its parent's. Nil when neither has one.
    public func emoji(for category: MoneyCategory) -> String? {
        [category.emoji, category.parentID.flatMap { byID[$0]?.emoji } ?? ""].first { !$0.isEmpty }
    }

    /// Such as `Food, Groceries`.
    public func fullName(of category: MoneyCategory) -> String {
        [category.parentID.flatMap { byID[$0]?.name }, category.name].compactMap(\.self).joined(separator: ", ")
    }
}

extension MoneyCategory {
    /// Common categories to begin with. The user can change or delete each one.
    public static func starters(newID: () -> UUID = { UUID() }) -> [MoneyCategory] {
        typealias Line = (emoji: String, name: String)
        let expenses: [(Line, [Line])] = [
            (("🍔", "Food"), [("🛒", "Groceries"), ("🍽️", "Eating out")]),
            (("🏠", "Home"), [("🔑", "Rent"), ("💡", "Electricity"), ("🛜", "Internet")]),
            (("🚕", "Transport"), [("⛽️", "Fuel"), ("🚌", "Bus and train")]),
            (("🛍️", "Shopping"), []),
            (("💊", "Health"), []),
            (("🎬", "Entertainment"), []),
            (("📚", "Education"), []),
            (("🎁", "Gifts"), []),
        ]
        let income: [Line] = [("💰", "Salary"), ("🏦", "Interest"), ("🎁", "Gift")]
        return expenses.flatMap { main, subcategories in
            let parent = MoneyCategory(id: newID(), name: main.name, emoji: main.emoji, breaksStreak: StreakDefault.breaksStreak(main.name))
            return [parent] + subcategories.map {
                MoneyCategory(id: newID(), name: $0.name, emoji: $0.emoji, parentID: parent.id, breaksStreak: StreakDefault.breaksStreak($0.name, inside: parent))
            }
        } + income.map { MoneyCategory(id: newID(), name: $0.name, emoji: $0.emoji, kind: .income) }
    }
}
