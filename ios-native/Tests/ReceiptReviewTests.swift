import Testing
@testable import Cuadra

@Suite struct ReceiptReviewTests {
    @Test func confidenceFlagsMissingReceiptFields() {
        let lines = ["CAFETERIA CENTRAL", "TOTAL 12.50", "USD"]
        let result = ReceiptParser.parse(lines)
        #expect(ReceiptParser.currency(lines) == "USD")
        #expect(ReceiptParser.confidence(result, lines: lines) == 90)
    }
}
