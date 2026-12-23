/// An amount of money in whole paise, so sums never drift.
public struct Money: Hashable, Comparable, Codable, Sendable {
    public var paise: Int64

    public static let zero = Money(paise: 0)

    public init(paise: Int64) { self.paise = paise }

    public init(rupees: Int64, paise: Int64 = 0) { self.paise = rupees * 100 + paise }

    public var isNegative: Bool { paise < 0 }

    public static func < (a: Money, b: Money) -> Bool { a.paise < b.paise }
    public static func + (a: Money, b: Money) -> Money { Money(paise: a.paise + b.paise) }
    public static func - (a: Money, b: Money) -> Money { Money(paise: a.paise - b.paise) }
    public static prefix func - (a: Money) -> Money { Money(paise: -a.paise) }
    public static func * (a: Money, times: Int) -> Money { Money(paise: a.paise * Int64(times)) }
    public static func += (a: inout Money, b: Money) { a = a + b }
    public static func -= (a: inout Money, b: Money) { a = a - b }
}

extension Money {
    public struct Parts: Hashable, Sendable {
        public let isNegative: Bool
        /// Rupees grouped the Indian way, such as `12,34,567`.
        public let whole: String
        /// Always two digits.
        public let fraction: String
    }

    public var parts: Parts {
        let size = paise.magnitude
        let fraction = size % 100
        return Parts(isNegative: isNegative, whole: Self.grouped(size / 100),
                     fraction: fraction < 10 ? "0\(fraction)" : "\(fraction)")
    }

    /// `₹1,20,000`, or `₹1,20,000.50` when there are paise to show.
    public func formatted(alwaysShowPaise: Bool = false) -> String {
        let p = parts
        let tail = alwaysShowPaise || p.fraction != "00" ? ".\(p.fraction)" : ""
        return "\(p.isNegative ? "-" : "")₹\(p.whole)\(tail)"
    }

    /// The nearest whole rupees. Halves go away from zero.
    public var inWholeRupees: Money { Money(rupees: (paise + (isNegative ? -50 : 50)) / 100) }

    /// `5,767` for ₹5,766.66, where there is no room for more.
    public var wholeRupees: String {
        let whole = inWholeRupees
        return "\(whole.isNegative ? "-" : "")\(whole.parts.whole)"
    }

    /// Last three digits, then groups of two.
    private static func grouped(_ rupees: UInt64) -> String {
        var rest = Substring(String(rupees))
        var groups = [String(rest.suffix(3))]
        rest = rest.dropLast(3)
        while !rest.isEmpty {
            groups.append(String(rest.suffix(2)))
            rest = rest.dropLast(2)
        }
        return groups.reversed().joined(separator: ",")
    }
}

extension Sequence where Element == Money {
    public func sum() -> Money { reduce(.zero, +) }
}

extension Double {
    /// A part of 1 as a whole percentage. A little never reads as nothing, and nearly all or a bit more never as exactly all.
    var asPercent: String {
        let percent = Int((self * 100).rounded())
        if self > 0, self < 0.01 { return "<1%" }
        if percent == 100, self != 1 { return self < 1 ? ">99%" : ">100%" }
        return "\(percent)%"
    }
}
