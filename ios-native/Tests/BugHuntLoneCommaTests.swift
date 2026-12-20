import Testing
import Foundation
@testable import Cuadra

@Suite struct SmartEntryLoneCommaTests {
    private func amount(_ text: String) -> Double? { SmartEntry.parse(text, accounts: [], isIncome: false, history: [], decimalSeparator: ".").amount }
    @Test func aLoneCommaBeforeOneOrTwoDigitsIsADecimalMark() {
        #expect(amount("Cena 12,50") == 12.5)
        #expect(amount("Cena 12,5") == 12.5)
        #expect(amount("Cena 12.5") == 12.5)
    }
    @Test func aCommaBeforeThreeDigitsStaysThousands() {
        #expect(amount("Cena 1,250") == 1_250)
        #expect(amount("Renta 1,250,000") == 1_250_000)
    }
}
