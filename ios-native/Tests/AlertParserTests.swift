import Testing
@testable import Cuadra

@Suite struct AlertParserTests {
    @Test func spanishPurchase() {
        let r = AlertParser.parse("Compra de $45.50 en Super Mart con tu tarjeta terminada en 1234 el 2026-05-12.")
        #expect(r == .init(cents: 4_550, currency: nil, merchant: "Super Mart", last4: "1234", date: "2026-05-12", isIncome: false))
    }

    @Test func englishWithCurrencyCode() {
        let r = AlertParser.parse("You spent USD 12.99 at Coffee House using card ending in 9876")
        #expect(r.cents == 1_299)
        #expect(r.currency == "USD")
        #expect(r.merchant == "Coffee House")
        #expect(r.last4 == "9876")
    }

    @Test func depositIsIncomeAndSkipsAccountPhrase() {
        let r = AlertParser.parse("Depósito recibido: €1.250,00 en tu cuenta")
        #expect(r.cents == 125_000)
        #expect(r.currency == "EUR")
        #expect(r.isIncome)
        #expect(r.merchant == nil)
    }

    @Test func maskedCardDigitsAreNotTheAmount() {
        let r = AlertParser.parse("Card ****4321 charged 7.25 at Taxi Co")
        #expect(r.cents == 725)
        #expect(r.last4 == "4321")
    }

    @Test func noAmountGivesNil() {
        #expect(AlertParser.parse("Tu estado de cuenta está listo").cents == nil)
    }
}
