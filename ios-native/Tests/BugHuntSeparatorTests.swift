import Testing
import Foundation
@testable import Cuadra

@Suite struct TypedAmountSeparatorTests {
    private func dot(_ raw: String) -> Double { SmartEntry.amount(from: raw, decimalSeparator: ".") }
    private func comma(_ raw: String) -> Double { SmartEntry.amount(from: raw, decimalSeparator: ",") }

    @Test func dotDecimalLocalesKeepTheOldReadings() {
        #expect(dot("1.250,50") == 1_250.5)
        #expect(dot("1,250") == 1_250)
        #expect(dot("12,50") == 12.5)
        #expect(dot("350.50.") == 350.5)
        #expect(dot("1,250,000") == 1_250_000)
        #expect(dot("12.5") == 12.5)
        #expect(dot("12,5") == 12.5)
        #expect(dot("12.500") == 12.5)
    }

    @Test func commaDecimalLocalesReadAThreeDigitDotAsThousandsAndACommaAsDecimal() {
        #expect(comma("12.500") == 12_500)
        #expect(comma("1,250") == 1.25)
        #expect(comma("1.250,50") == 1_250.5)
        #expect(comma("12,50") == 12.5)
        #expect(comma("350.50.") == 350.5)
        #expect(comma("1,250,000") == 1_250_000)
        #expect(comma("12.5") == 12.5)
        #expect(comma("12,5") == 12.5)
        #expect(comma("1.250.000") == 1_250_000)
    }

    @Test func theLocaleSeparatorReachesTheParser() {
        #expect(SmartEntry.parse("Cena 12.500", accounts: [], isIncome: false, history: [], decimalSeparator: ",").amount == 12_500)
        #expect(SmartEntry.parse("Cena 12.500", accounts: [], isIncome: false, history: [], decimalSeparator: ".").amount == 12.5)
    }
}
