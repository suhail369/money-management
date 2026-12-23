import Foundation

/// Arithmetic behind the amount keypad.
public struct Calculator: Hashable, Sendable {
    public enum Key: Hashable, Sendable { case digit(Int), point, add, subtract, multiply, divide, delete, clear }

    private enum Operator: Character, Sendable { case add = "+", subtract = "−", multiply = "×", divide = "÷" }
    private enum Part: Hashable, Sendable { case number(String), op(Operator) }

    private static let maxDigits = 9
    private var parts: [Part] = []
    /// The amount was filled in for the user, so the first digit begins a new one. An operator or delete goes on from it.
    private var isReplacedByTyping = false

    public init() {}

    public init(_ amount: Money, isReplacedByTyping: Bool = false) {
        let size = amount.paise.magnitude
        guard size > 0 else { return }
        let paise = size % 100
        parts = [.number(paise == 0 ? "\(size / 100)" : "\(size / 100).\(paise < 10 ? "0" : "")\(paise)")]
        self.isReplacedByTyping = isReplacedByTyping
    }

    public var isEmpty: Bool { parts.isEmpty }

    public var hasOperator: Bool { parts.contains { if case .op = $0 { true } else { false } } }

    public mutating func press(_ key: Key) {
        if isReplacedByTyping {
            switch key {
            case .digit, .point: parts = []
            default: break
            }
            isReplacedByTyping = false
        }
        switch key {
        case .digit(let digit): type(digit)
        case .point: editNumber { $0.contains(".") ? $0 : ($0.isEmpty ? "0." : $0 + ".") }
        case .add: put(.add)
        case .subtract: put(.subtract)
        case .multiply: put(.multiply)
        case .divide: put(.divide)
        case .delete: delete()
        case .clear: parts = []
        }
    }

    private mutating func type(_ digit: Int) {
        editNumber { text in
            if let point = text.firstIndex(of: ".") {
                return text.distance(from: point, to: text.endIndex) > 2 ? text : text + "\(digit)"
            }
            if text == "0" { return "\(digit)" }
            return text.count >= Self.maxDigits ? text : text + "\(digit)"
        }
    }

    private mutating func editNumber(_ edit: (String) -> String) {
        if case .number(let text) = parts.last {
            parts[parts.count - 1] = .number(edit(text))
        } else {
            parts.append(.number(edit("")))
        }
    }

    private mutating func put(_ op: Operator) {
        switch parts.last {
        case nil: return
        case .op: parts[parts.count - 1] = .op(op)
        case .number: parts.append(.op(op))
        }
    }

    private mutating func delete() {
        guard case .number(let text) = parts.last, text.count > 1 else {
            _ = parts.popLast()
            return
        }
        parts[parts.count - 1] = .number(String(text.dropLast()))
    }

    /// The result rounded to the nearest paisa, or nil when dividing by zero. A trailing operator is ignored.
    public var value: Money? {
        var sum = Decimal(0)
        var term = Decimal(0)
        var pending = Operator.add
        for part in parts {
            switch part {
            case .op(let op):
                pending = op
            case .number(let text):
                let number = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) ?? 0
                switch pending {
                case .add: (sum, term) = (sum + term, number)
                case .subtract: (sum, term) = (sum + term, -number)
                case .multiply: term *= number
                case .divide:
                    guard number != 0 else { return nil }
                    term /= number
                }
            }
        }
        var exact = (sum + term) * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &exact, 0, .plain)
        guard rounded.magnitude < 1_000_000_000_000_000 else { return nil }
        return Money(paise: NSDecimalNumber(decimal: rounded).int64Value)
    }

    /// What was typed, with rupees grouped the Indian way.
    public var display: String {
        guard !parts.isEmpty else { return "0" }
        return parts.map { part in
            switch part {
            case .op(let op): return String(op.rawValue)
            case .number(let text):
                let pieces = text.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
                let whole = Money(rupees: Int64(pieces[0]) ?? 0).parts.whole
                return pieces.count == 2 ? "\(whole).\(pieces[1])" : whole
            }
        }.joined(separator: " ")
    }
}
