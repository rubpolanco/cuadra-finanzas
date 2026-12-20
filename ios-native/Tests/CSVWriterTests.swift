import Foundation
import Testing
@testable import Cuadra

/// Synthetic data only.
@Suite struct CSVWriterTests {
    @Test func simpleRowsAreUnchanged() {
        #expect(CSVWriter.document([["a", "b"], ["2026-11-01", "Super", "-19.5"]], lineEnding: "\n") == "a,b\n2026-11-01,Super,-19.5")
    }

    @Test func quotesCommasQuotesAndNewlines() {
        #expect(CSVWriter.field("Tienda, Central") == "\"Tienda, Central\"")
        #expect(CSVWriter.field("dijo \"hola\"") == "\"dijo \"\"hola\"\"\"")
        #expect(CSVWriter.field("uno\ndos") == "\"uno\ndos\"")
        #expect(CSVWriter.field("uno\r\ndos") == "\"uno\r\ndos\"")
        #expect(CSVWriter.field("Café ñandú") == "Café ñandú")
    }

    @Test func defaultsToCRLFAndOptionalBOM() {
        #expect(CSVWriter.document([["a"], ["b"]]) == "a\r\nb")
        #expect(CSVWriter.document([["a"]], withBOM: true).hasPrefix("\u{FEFF}"))
        #expect(!CSVWriter.document([["a"]]).hasPrefix("\u{FEFF}"))
    }

    @Test(arguments: ["=SUM(A1)", "+1+1", "-cmd", "@x", "\tx"])
    func formulaGuardPrefixesAnApostrophe(_ text: String) {
        #expect(CSVWriter.field(text, spreadsheetSafe: true) == "'" + text)
        #expect(CSVWriter.field(text) == text)
    }

    @Test func guardLeavesNumbersAndPlainTextAlone() {
        #expect(CSVWriter.field("-19.99", spreadsheetSafe: true) == "-19.99")
        #expect(CSVWriter.field("1500.0", spreadsheetSafe: true) == "1500.0")
        #expect(CSVWriter.field("Super", spreadsheetSafe: true) == "Super")
        #expect(CSVWriter.field("=A,B", spreadsheetSafe: true) == "\"'=A,B\"")
    }

    @Test func centsToDecimalWithoutFloatingError() {
        #expect(CSVWriter.decimal(cents: -1999) == "-19.99")
        #expect(CSVWriter.decimal(cents: 5) == "0.05")
        #expect(CSVWriter.decimal(cents: -5) == "-0.05")
        #expect(CSVWriter.decimal(cents: 0) == "0.00")
        #expect(CSVWriter.decimal(cents: 100_000) == "1000.00")
    }
}

@Suite struct CentsConvertTests {
    @Test func roundsToWholeCents() {
        #expect(Cents.convert(1000, rate: 60.5) == 60_500)
        #expect(Cents.convert(1, rate: 0.5) == 1)      // 0.5 rounds up
        #expect(Cents.convert(3, rate: 0.5) == 2)      // 1.5 rounds up
        #expect(Cents.convert(1, rate: 0.49) == 0)
    }

    @Test func staysFiniteWithHugeInput() {
        #expect(Cents.convert(Int.max / 2, rate: 1e9) == Int(1e15))
        #expect(Cents.convert(5, rate: .nan) == 0)
    }
}

@Suite struct TxPartsTests {
    private func tx(_ cents: Int, _ splits: [Split]?) -> Tx {
        Tx(id: "t", merchant: "Super", category: "Alimentación", accountName: "Efectivo", amountCents: cents, currency: "DOP", occurredOn: "2026-11-05", reviewed: true, tags: nil, splits: splits)
    }

    @Test func noSplitsIsOnePart() {
        let parts = TxParts.parts(tx(-100_000, nil))
        #expect(parts.count == 1 && parts[0].category == "Alimentación" && parts[0].cents == 100_000)
    }

    @Test func splitsLandInTheirOwnCategories() {
        let parts = TxParts.parts(tx(-100_000, [Split(category: "Alimentación", amount: 600), Split(category: "Hogar", amount: 400)]))
        #expect(parts.map(\.category) == ["Alimentación", "Hogar"])
        #expect(parts.map(\.cents) == [60_000, 40_000])
    }

    @Test func oneCentGapIsAbsorbedByTheLastPart() {
        let parts = TxParts.parts(tx(-1_000, [Split(category: "A", amount: 3.33), Split(category: "B", amount: 3.33), Split(category: "C", amount: 3.33)]))
        #expect(parts.reduce(0) { $0 + $1.cents } == 1_000)
    }

    @Test func splitsThatDoNotAddUpFallBackToTheCategory() {
        let parts = TxParts.parts(tx(-100_000, [Split(category: "Hogar", amount: 400)]))
        #expect(parts.count == 1 && parts[0].category == "Alimentación" && parts[0].cents == 100_000)
    }

    @Test func incomeSizeIsMagnitude() {
        #expect(TxParts.parts(tx(50_000, nil))[0].cents == 50_000)
    }
}
