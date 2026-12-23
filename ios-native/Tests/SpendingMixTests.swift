import Foundation
import Testing
@testable import Cuadra

/// Synthetic data only.
@Suite struct SpendingMixTests {
    private let id: Aggregates.Convert = { amount, _ in amount }
    private func tx(_ category: String, _ amount: Int, _ date: String) -> Tx {
        Tx(id: UUID().uuidString, merchant: "Comercio", category: category, accountName: "Efectivo", amountCents: amount * 100, currency: "DOP", occurredOn: date, reviewed: true, tags: nil)
    }

    @Test func topFourAndOthersAddUpToTheMonth() {
        let data = [tx("A", -50, "2026-11-01"), tx("B", -30, "2026-11-02"), tx("C", -10, "2026-11-03"), tx("D", -5, "2026-11-04"),
                    tx("E", -3, "2026-11-05"), tx("F", -2, "2026-11-06"), tx("Ingresos", 900, "2026-11-01"), tx("A", -999, "2026-10-01")]
        let parts = SpendingMix.split(data, monthPrefix: "2026-11", convert: id)
        #expect(parts.map(\.name) == ["A", "B", "C", "D", "Otros gastos agrupados"])
        #expect(parts.last?.isOther == true && parts.last?.amount == 5)
        #expect(abs(parts.reduce(0) { $0 + $1.share } - 1) < 0.0001)
    }

    @Test func fewCategoriesHaveNoOthersAndNoSpendingIsEmpty() {
        #expect(SpendingMix.split([tx("A", -10, "2026-11-01")], monthPrefix: "2026-11", convert: id).count == 1)
        #expect(SpendingMix.split([tx("Ingresos", 10, "2026-11-01")], monthPrefix: "2026-11", convert: id).isEmpty)
    }

    @Test func moversRankByAbsoluteChange() {
        let data = [tx("A", -100, "2026-11-01"), tx("A", -50, "2026-10-01"),   // +50, +100%
                    tx("B", -10, "2026-11-01"), tx("B", -80, "2026-10-01"),   // -70, -88%
                    tx("C", -30, "2026-11-01"),                               // new, +30
                    tx("D", -5, "2026-11-01"), tx("D", -5, "2026-10-01")]     // flat, left out
        let moved = SpendingMix.movers(data, month: "2026-11", previous: "2026-10", convert: id)
        #expect(moved.map(\.name) == ["B", "A", "C"])
        #expect(moved[0].change == -88 && moved[1].change == 100)
        #expect(moved[2].change == nil && moved[2].delta == 30)
    }

    @Test func categoryThatStoppedShowsAsMinusHundred() {
        let moved = SpendingMix.movers([tx("A", -40, "2026-10-01")], month: "2026-11", previous: "2026-10", convert: id)
        #expect(moved.first?.change == -100 && moved.first?.delta == -40)
    }
}
