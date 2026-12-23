import Foundation

/// What was paid in another currency, such as US$12.50. The entry itself is in rupees.
public struct ForeignAmount: Hashable, Sendable {
    /// Some currencies have three decimals.
    public let thousandths: Int64
    /// Such as `USD`.
    public let code: String

    /// Nil when it isn't above zero, is far too large, or isn't in another currency.
    public init?(thousandths: Int64, code: String) {
        guard (1...999_999_999_999).contains(thousandths), code != "INR", code.count == 3, code.allSatisfy({ ("A"..."Z").contains($0) }) else { return nil }
        (self.thousandths, self.code) = (thousandths, code)
    }

    public init?(_ amount: Decimal?, code: String) {
        guard let amount, amount.magnitude < 1_000_000_000 else { return nil }
        self.init(thousandths: NSDecimalNumber(decimal: (amount * 1_000).rounded(0)).int64Value, code: code)
    }

    public var amount: Decimal { Decimal(thousandths) / 1_000 }

    /// How many rupees one of it cost.
    public func rate(for rupees: Money) -> ExchangeRate { ExchangeRate(rupees.decimal / amount) }

    /// `US$12.50`, or `KWD 12.345` for currencies without a sign of their own.
    public func formatted() -> String {
        let sign = Currencies.sign(of: code)
        return sign + (sign.last?.isLetter == true ? "\u{A0}" : "") + amount.grouped(decimals: 3)
    }

    /// `US$12.50 at ₹88.40`.
    public func text(for rupees: Money) -> String { "\(formatted()) at \(rate(for: rupees).formatted())" }

    /// Such as `1250.50`, for programs.
    var plainText: String { amount.grouped(decimals: 3, alwaysShowsDecimals: true).filter { $0 != "," } }
}

/// Rupees for one of another currency.
public struct ExchangeRate: Hashable, Sendable {
    public let rupees: Decimal

    public init(_ rupees: Decimal) { self.rupees = rupees }

    /// Two decimals say enough about a dollar, but not about a yen or a rupiah.
    public var shown: Decimal {
        if rupees >= 10 { return rupees.rounded(2) }
        var places = 4, size = rupees
        while size > 0, size < Decimal(sign: .plus, exponent: -1, significand: 1), places < 12 { (size, places) = (size * 10, places + 1) }
        return rupees.rounded(places)
    }

    public func formatted() -> String { "₹\(shown.grouped(decimals: 12))" }
}

public struct Currency: Identifiable, Hashable, Sendable {
    public let code: String
    public let name: String
    public var id: String { code }
}

public enum Currencies {
    /// English, where a dollar says whose it is.
    private static let locale = Locale(identifier: "en_GB")

    /// Every currency but the rupee, by name.
    public static let all = Locale.commonISOCurrencyCodes.filter { $0 != "INR" }.map(named).sorted { $0.name < $1.name }

    public static func named(_ code: String) -> Currency { Currency(code: code, name: locale.localizedString(forCurrencyCode: code) ?? code) }

    /// `US$`, or the code when there is no sign.
    public static func sign(of code: String) -> String {
        let formatter = NumberFormatter()
        (formatter.locale, formatter.numberStyle, formatter.currencyCode) = (locale, .currency, code)
        return formatter.currencySymbol.trimmingCharacters(in: .whitespaces)
    }

    /// By name or code. Everything when nothing was typed.
    public static func search(_ text: String) -> [Currency] {
        let words = EntryQuery(text: text).words.map(\.letters)
        return all.filter { currency in
            let letters = EntrySearch.letters("\(currency.name)\n\(currency.code)")
            return words.allSatisfy { EntrySearch.has($0, in: letters) }
        }
    }
}

/// The amount, the rate and the rupees, of which the user types two.
public struct CurrencyExchange: Hashable, Sendable {
    public private(set) var code: String
    public private(set) var amount: Decimal?
    /// Rupees for one of the currency.
    public private(set) var rate: Decimal?
    public private(set) var rupees: Money?
    /// The rupees follow the rate. Otherwise they were typed, and the rate follows them.
    private var keepsRate = true

    public init(code: String, original: ForeignAmount?, rupees: Money?, lastRate: Decimal?) {
        (self.code, amount) = (code, original?.amount)
        self.rupees = rupees.flatMap { $0 > .zero ? $0 : nil }
        keepsRate = self.rupees == nil || (original != nil && lastRate != nil && Self.rupees(for: amount, at: lastRate) == self.rupees)
        if keepsRate { rate = lastRate }
        update()
    }

    /// Nil until everything is known.
    public var result: (original: ForeignAmount, rupees: Money)? {
        guard let original = ForeignAmount(amount, code: code), let rupees, rate != nil else { return nil }
        return (original, rupees)
    }

    public mutating func setAmount(_ amount: Decimal?) {
        self.amount = Self.positive(amount)
        update()
    }

    public mutating func setRate(_ rate: Decimal?) {
        (self.rate, keepsRate) = (Self.positive(rate), true)
        update()
    }

    public mutating func setRupees(_ rupees: Money?) {
        (self.rupees, keepsRate) = (rupees.flatMap { $0 > .zero ? $0 : nil }, false)
        update()
    }

    /// Rupees that were typed stay, because that is what was paid.
    public mutating func choose(_ code: String, lastRate: Decimal?) {
        guard code != self.code else { return }
        self.code = code
        if rupees == nil { keepsRate = true }
        if keepsRate { rate = lastRate }
        update()
    }

    private mutating func update() {
        if keepsRate {
            rupees = Self.rupees(for: amount, at: rate)
        } else {
            rate = amount.flatMap { amount in rupees.map { $0.decimal / amount } }
        }
    }

    private static func positive(_ number: Decimal?) -> Decimal? { number.flatMap { $0 > 0 ? $0 : nil } }

    /// Nil when it is less than a paisa, or more than the keypad can show.
    private static func rupees(for amount: Decimal?, at rate: Decimal?) -> Money? {
        guard let amount, let rate else { return nil }
        let paise = (amount * rate * 100).rounded(0)
        return paise >= 1 && paise < 100_000_000_000 ? Money(paise: NSDecimalNumber(decimal: paise).int64Value) : nil
    }
}

extension Ledger {
    /// The ones on entries, last used first.
    public var usedCurrencies: [String] {
        var seen = Set<String>()
        return entries.filter { $0.original != nil }.sorted { $0.createdAt > $1.createdAt }.compactMap(\.original?.code).filter { seen.insert($0).inserted }
    }

    /// What one of it cost in rupees the last time. `besides` is the entry being changed.
    public func lastRate(for code: String, besides id: UUID? = nil) -> Decimal? {
        let last = entries.filter { $0.original?.code == code && $0.id != id }.max { $0.createdAt < $1.createdAt }
        return last.flatMap { entry in entry.original.map { $0.rate(for: entry.amount).rupees } }
    }
}

extension Money {
    public var decimal: Decimal { Decimal(paise) / 100 }
}

extension Decimal {
    /// Halves go away from zero.
    func rounded(_ places: Int) -> Decimal {
        var number = self, result = Decimal()
        NSDecimalRound(&result, &number, places, .plain)
        return result
    }

    /// Grouped the Indian way, with none or at least two decimals. For amounts that aren't below zero.
    func grouped(decimals: Int, alwaysShowsDecimals: Bool = false) -> String {
        let pieces = "\(rounded(decimals))".split(separator: ".")
        var fraction = pieces.count > 1 ? String(pieces[1]) : ""
        if !fraction.isEmpty || alwaysShowsDecimals { while fraction.count < 2 { fraction += "0" } }
        return Money(rupees: Int64(pieces[0]) ?? 0).parts.whole + (fraction.isEmpty ? "" : ".\(fraction)")
    }
}
