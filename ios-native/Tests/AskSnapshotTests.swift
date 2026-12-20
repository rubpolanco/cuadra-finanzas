import Testing
import Foundation
@testable import Cuadra

@Suite(.serialized) @MainActor
struct AskSnapshotTests {
    private func store(_ txs: [Tx]) -> Store { let s = Store(); s.isDemo = true; s.transactions = txs; return s }

    @Test func copiesTheStoreAndListsCurrenciesWithoutARate() {
        let tx = Tx(id: "1", merchant: "Shop", category: "Compras", accountName: "x", amountCents: -1_000, currency: "XYZ", occurredOn: "2026-05-02", reviewed: true, tags: nil)
        let data = store([tx]).askData()
        #expect(data.transactions.count == 1)
        #expect(data.missingRates.contains("XYZ"))
        #expect(data.convert(10, "XYZ") == 10)
        #expect(data.safe != nil)
    }

    @Test func anEmptyStoreHasNoSafeToSpendFigure() {
        let data = store([]).askData()
        #expect(data.safe == nil)
        #expect(data.subscriptionCount == 0)
        #expect(AskEngine.answer(.safeToSpend, data).figures.isEmpty)
    }
}
