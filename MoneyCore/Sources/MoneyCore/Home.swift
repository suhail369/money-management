import CoreGraphics
import Foundation

/// The parts of Home below the totals: their order, and which ones the user took off. `regular` is subscriptions and EMIs, and `loans` are those with details.
public struct HomeLayout: Equatable, Sendable, RawRepresentable {
    public enum Part: String, CaseIterable, Sendable { case bills, budget, regular, loans, accounts, cards, others, family, familyCards }

    public private(set) var parts = Part.allCases
    public private(set) var offHome: Set<Part> = []

    public init() {}

    /// Saved as names, with a minus before those that are off Home. Names this version doesn't know are skipped.
    public init?(rawValue: String) {
        parts = []
        for word in rawValue.split(separator: ",") {
            let isOff = word.hasPrefix("-")
            guard let part = Part(rawValue: String(isOff ? word.dropFirst() : word)), !parts.contains(part) else { continue }
            parts.append(part)
            if isOff { offHome.insert(part) }
        }
        // A part that is missing goes after the one it usually follows.
        for (index, part) in Part.allCases.enumerated() where !parts.contains(part) {
            let before = index == 0 ? nil : parts.firstIndex(of: Part.allCases[index - 1])
            parts.insert(part, at: before.map { $0 + 1 } ?? 0)
        }
    }

    public var rawValue: String { parts.map { (offHome.contains($0) ? "-" : "") + $0.rawValue }.joined(separator: ",") }

    /// The new order of the parts that are showing. The others keep their places.
    public mutating func setOrder(_ shown: [Part]) { parts = parts.reordered(shown) }

    public mutating func toggle(_ part: Part) { offHome.formSymmetricDifference([part]) }
}

/// One card on Home: an account, or the credit cards that share a limit.
public struct HomeCard: Identifiable, Hashable, Sendable {
    public let id: CreditLine.ID
    public let accountIDs: [UUID]
    /// The user doesn't want to see it on Home. It still counts in the totals.
    public let isOffHome: Bool
}

extension Ledger {
    /// The cards in one part of Home, in the user's order, with those taken off it. Hidden accounts have none.
    public func homeCards(_ part: HomeLayout.Part) -> [HomeCard] {
        switch part {
        case .bills, .budget, .regular: []
        case .accounts: homeCards { $0.owner == .mine && $0.group.isSpendable }
        case .loans: homeCards { $0.owner == .mine && loan($0.id) != nil }
        case .others: homeCards { $0.owner == .mine && !$0.group.isSpendable && loan($0.id) == nil }
        case .family: homeCards { $0.owner == .family }
        case .cards: limitCards(.mine)
        case .familyCards: limitCards(.family)
        }
    }

    /// Every account, with the cards of one part in this order and the rest where they were.
    public func accountOrder(putting cards: [HomeCard]) -> [UUID] { accounts.map(\.id).reordered(cards.flatMap(\.accountIDs)) }

    private func homeCards(where belongs: (Account) -> Bool) -> [HomeCard] {
        accounts.filter { $0.group != .creditCard && !$0.isHidden && belongs($0) }
            .map { HomeCard(id: .account($0.id), accountIDs: [$0.id], isOffHome: $0.isOffHome) }
    }

    /// A limit shared by the user and family is the user's.
    private func limitCards(_ owner: Owner) -> [HomeCard] {
        creditLineIDs.compactMap { id in
            let all = cards(in: id), shown = all.filter { !$0.isHidden }
            guard all.contains(where: { $0.owner == .mine }) == (owner == .mine) else { return nil }
            return HomeCard(id: id, accountIDs: shown.map(\.id), isOffHome: shown.allSatisfy(\.isOffHome))
        }
    }
}

extension Array where Element: Hashable {
    /// Puts some of the elements in a new order, in the places those had. The rest don't move.
    func reordered(_ some: [Element]) -> [Element] {
        let moving = Set(some)
        var next = some.makeIterator()
        return map { moving.contains($0) ? next.next() ?? $0 : $0 }
    }
}

/// Works out where a card that is being dragged belongs.
public enum DropPlace {
    /// `frames` are the places of all cards now, in order, with the dragged one at `current`.
    public static func index(of current: Int, at finger: CGPoint, among frames: [CGRect]) -> Int {
        guard frames.count > 1, let last = frames.last else { return current }
        if frames.allSatisfy({ $0.minX == last.minX }) {
            // One below the other: it passes a card at the middle, so a small card over a tall one doesn't jump back and forth.
            return frames.indices.count { $0 != current && frames[$0].midY < finger.y }
        }
        if let under = frames.firstIndex(where: { $0.contains(finger) }) { return under }
        let isAfterLast = finger.x > last.maxX && last.minY <= finger.y && finger.y <= last.maxY
        return isAfterLast ? frames.count - 1 : current
    }
}
