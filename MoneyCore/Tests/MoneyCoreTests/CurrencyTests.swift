import Foundation
import Testing
@testable import MoneyCore

@Suite struct CurrencyTests {
    private func dollars(_ thousandths: Int64) -> ForeignAmount { ForeignAmount(thousandths: thousandths, code: "USD")! }

    private func paid(_ original: ForeignAmount?, _ paise: Int64, note: String = "", hour: Int = 9, imported: Bool = false) -> LedgerEntry {
        LedgerEntry(kind: .expense, day: Sample.today, createdAt: Sample.at(hour), amount: Money(paise: paise), original: original, accountID: Sample.bank, note: note, isImported: imported)
    }

    // MARK: Text

    @Test(arguments: [
        (12_500, "USD", "US$12.50"), (12_000, "USD", "US$12"), (1_234_567_890, "EUR", "€12,34,567.89"), (12_345, "KWD", "KWD\u{A0}12.345"), (800_000, "JPY", "JP¥800"), (5, "GBP", "£0.005"),
    ])
    func amountsAreWrittenWithTheirCurrency(thousandths: Int64, code: String, text: String) throws {
        #expect(try #require(ForeignAmount(thousandths: thousandths, code: code)).formatted() == text)
    }

    @Test func onlyRealAmountsInOtherCurrencies() {
        #expect(ForeignAmount(thousandths: 0, code: "USD") == nil)
        #expect(ForeignAmount(thousandths: -5, code: "USD") == nil)
        #expect(ForeignAmount(thousandths: 5, code: "INR") == nil)
        #expect(ForeignAmount(thousandths: 5, code: "DOLLAR") == nil)
        #expect(ForeignAmount(thousandths: 5, code: "us") == nil)
        #expect(ForeignAmount(thousandths: .max, code: "USD") == nil)
        #expect(ForeignAmount(Decimal(string: "12.5"), code: "USD") == dollars(12_500))
        #expect(ForeignAmount(Decimal(string: "0.0001"), code: "USD") == nil)
    }

    @Test(arguments: [("88.4", "₹88.40"), ("88.437", "₹88.44"), ("4.6", "₹4.60"), ("3.98765", "₹3.9877"), ("0.587312", "₹0.5873"), ("0.0033214", "₹0.003321"), ("112000", "₹1,12,000")])
    func ratesShowWhatMatters(rate: String, text: String) { #expect(ExchangeRate(Decimal(string: rate)!).formatted() == text) }

    @Test func theEntryCardSaysBoth() { #expect(dollars(12_500).text(for: Money(rupees: 1_105)) == "US$12.50 at ₹88.40") }

    // MARK: Two of three fields make the third

    @Test func theRupeesFollowTheRate() {
        var form = CurrencyExchange(code: "USD", original: nil, rupees: nil, lastRate: Decimal(string: "88.4"))
        #expect(form.rate == Decimal(string: "88.4") && form.result == nil)
        form.setAmount(Decimal(string: "12.5"))
        #expect(form.rupees == Money(rupees: 1_105))
        form.setRate(Decimal(90))
        #expect(form.rupees == Money(rupees: 1_125))
        form.setAmount(Decimal(10))
        #expect(form.rupees == Money(rupees: 900) && form.rate == 90)
        #expect(form.result?.original == dollars(10_000) && form.result?.rupees == Money(rupees: 900))
        form.setAmount(nil)
        #expect(form.rupees == nil && form.rate == 90 && form.result == nil)
    }

    @Test func theRateFollowsTheRupees() {
        var form = CurrencyExchange(code: "USD", original: nil, rupees: nil, lastRate: Decimal(string: "88.4"))
        form.setAmount(Decimal(string: "12.5"))
        // What the bank really charged.
        form.setRupees(Money(rupees: 1_120))
        #expect(form.rate == Decimal(string: "89.6"))
        form.setAmount(Decimal(14))
        #expect(form.rupees == Money(rupees: 1_120) && form.rate == 80)
        form.setRupees(nil)
        #expect(form.rate == nil && form.result == nil)
        form.setRate(Decimal(50))
        #expect(form.rupees == Money(rupees: 700))
    }

    @Test func rupeesTypedBeforeStay() {
        var form = CurrencyExchange(code: "USD", original: nil, rupees: Money(rupees: 1_105), lastRate: Decimal(80))
        form.setAmount(Decimal(string: "12.5"))
        #expect(form.rupees == Money(rupees: 1_105) && form.rate == Decimal(string: "88.4"))
    }

    @Test func anotherCurrencyBringsItsOwnRate() {
        var form = CurrencyExchange(code: "USD", original: nil, rupees: nil, lastRate: Decimal(88))
        form.setAmount(Decimal(10))
        form.choose("EUR", lastRate: Decimal(100))
        #expect(form.rupees == Money(rupees: 1_000) && form.result?.original.code == "EUR")
        form.choose("GBP", lastRate: nil)
        #expect(form.rate == nil && form.rupees == nil)
        form.setRupees(Money(rupees: 1_180))
        form.choose("USD", lastRate: Decimal(88))
        // The rupees were typed, so they stay.
        #expect(form.rupees == Money(rupees: 1_180) && form.rate == 118)
    }

    @Test func openingItAgainShowsTheSame() {
        let form = CurrencyExchange(code: "USD", original: dollars(12_500), rupees: Money(rupees: 1_120), lastRate: Decimal(88))
        #expect(form.amount == Decimal(string: "12.5") && form.rate == Decimal(string: "89.6") && form.rupees == Money(rupees: 1_120))
        // The last rate made these rupees, so a corrected amount uses it again.
        var same = CurrencyExchange(code: "USD", original: dollars(10_000), rupees: Money(rupees: 880), lastRate: Decimal(88))
        same.setAmount(Decimal(20))
        #expect(same.rupees == Money(rupees: 1_760))
    }

    @Test func hugeAndTinyAmountsDoNotBreakIt() {
        var form = CurrencyExchange(code: "USD", original: nil, rupees: nil, lastRate: Decimal(999_999_999))
        form.setAmount(Decimal(999_999_999))
        #expect(form.rupees == nil && form.result == nil)
        form.setRate(Decimal(string: "0.000001"))
        form.setAmount(Decimal(string: "0.001"))
        #expect(form.result == nil)
        form.setAmount(0)
        form.setRupees(Money(rupees: 5))
        #expect(form.rate == nil && form.result == nil)
    }

    // MARK: Entries

    @Test func theLastRateAndCurrenciesComeFromEntries() {
        let ledger = Sample.ledger([paid(dollars(10_000), 88_000, hour: 8), paid(dollars(12_500), 112_000, hour: 10), paid(ForeignAmount(thousandths: 5_000, code: "EUR"), 50_000, hour: 9), paid(nil, 5)])
        #expect(ledger.usedCurrencies == ["USD", "EUR"])
        #expect(ledger.lastRate(for: "USD") == Decimal(string: "89.6"))
        #expect(ledger.lastRate(for: "USD", besides: ledger.entries[1].id) == 88)
        #expect(ledger.lastRate(for: "GBP") == nil)
    }

    @Test func currenciesAreFoundByNameAndCode() {
        #expect(Currencies.all.count > 100 && !Currencies.all.map(\.code).contains("INR"))
        #expect(Currencies.search("dollar").map(\.code).contains("SGD"))
        #expect(Currencies.search("usd").map(\.code) == ["USD"])
        #expect(Currencies.search("zzz").isEmpty)
    }

    @Test func editingKeepsItAndCopyingLeavesItOut() {
        let entry = paid(dollars(12_500), 110_500), ledger = Sample.ledger([entry])
        #expect(ledger.draft(editing: entry).original == entry.original)
        #expect(ledger.draft(EntryTemplate(entry), on: Sample.today, categories: CategoryTree()).original == nil)
    }

    @Test func searchFindsTheOriginalAmount() {
        let search = EntrySearch(ledger: Sample.ledger([paid(dollars(12_500), 110_500, note: "App"), paid(dollars(1_250_000), 90_00, note: "Phone"), paid(nil, 1_250, note: "Tea")]), categories: CategoryTree())
        func notes(_ text: String) -> [String] { search.results(for: EntryQuery(text: text)).entries.map(\.note).sorted() }
        #expect(notes("usd") == ["App", "Phone"])
        #expect(notes("us dollar 12.5") == ["App"])
        #expect(notes("US$12.50") == ["App"])
        #expect(notes("1,250") == ["Phone"])
        #expect(notes("1250") == ["Phone"])
        #expect(notes("12.5") == ["App", "Tea"])
        #expect(notes("1105") == ["App"])
    }
}
