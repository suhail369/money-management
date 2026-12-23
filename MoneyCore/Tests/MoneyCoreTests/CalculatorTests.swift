import Testing
@testable import MoneyCore

@Suite struct CalculatorTests {
    func typed(_ keys: String, after start: Calculator = Calculator()) -> Calculator {
        var c = start
        for key in keys {
            switch key {
            case "+": c.press(.add)
            case "-": c.press(.subtract)
            case "×": c.press(.multiply)
            case "÷": c.press(.divide)
            case ".": c.press(.point)
            case "<": c.press(.delete)
            default: c.press(.digit(key.wholeNumberValue!))
            }
        }
        return c
    }

    @Test(arguments: [
        ("640", 64_000), ("120+80×2", 28_000), ("100÷3", 3_333), ("200÷3", 6_667), ("50-20-5", 2_500),
        ("12.345", 1_234), ("0.05", 5), (".5", 50), ("007", 700), ("90+", 9_000), ("90+×2", 18_000),
        ("0.1+0.2", 30), ("12+34<<<", 1_200), ("5<", 0), ("", 0), ("10÷4×4", 1_000),
    ] as [(String, Int64)])
    func works(keys: String, paise: Int64) {
        #expect(typed(keys).value == Money(paise: paise))
    }

    @Test func dividingByZeroHasNoAnswer() {
        #expect(typed("5÷0").value == nil)
    }

    @Test func showsWhatWasTyped() {
        #expect(typed("120000+80.5×2").display == "1,20,000 + 80.5 × 2")
        #expect(typed("12.").display == "12.")
        #expect(typed("").display == "0")
        #expect(typed("120+").hasOperator)
        #expect(!typed("120").hasOperator)
    }

    @Test func stopsAtNineDigits() {
        #expect(typed("12345678901").value == Money(rupees: 123_456_789))
    }

    @Test func startsFromAnAmount() {
        var c = Calculator(Money(rupees: 640, paise: 50))
        #expect(c.display == "640.50")
        c.press(.add); c.press(.digit(1))
        #expect(c.value == Money(rupees: 641, paise: 50))
        #expect(Calculator(Money(rupees: 640)).display == "640")
    }

    // MARK: An amount that was filled in

    @Test(arguments: [
        ("5", 500), ("55", 5_500), (".5", 50), ("+20", 27_050), ("×2", 50_100), ("<", 25_050), ("<<", 25_000), ("<7", 25_057), ("+20<<<", 25_050), ("", 25_050),
    ] as [(String, Int64)])
    func typingReplacesWhatWasFilledIn(keys: String, paise: Int64) {
        #expect(typed(keys, after: Calculator(Money(paise: 25_050), isReplacedByTyping: true)).value == Money(paise: paise))
    }

    @Test func typingContinuesAnAmountBeingEdited() {
        #expect(typed("5", after: Calculator(Money(rupees: 25))).value == Money(rupees: 255))
    }
}
