import Testing
@testable import Cuadra

@Suite struct NetWorthExplanationTests {
    @Test func separatesIncomeFromSpending() {
        let txs = [
            Tx(id: "in", merchant: "Trabajo", category: "Ingresos", accountName: "Cuenta", amountCents: 100_000, currency: "DOP", occurredOn: "2026-12-10", reviewed: true),
            Tx(id: "out", merchant: "Comida", category: "Alimentación", accountName: "Cuenta", amountCents: -25_000, currency: "DOP", occurredOn: "2026-12-11", reviewed: true)
        ]
        let reasons = NetWorthExplanation.make(month: "2026-12", deltaCents: 75_000, transactions: txs, payments: [], assets: [], valuations: []) { cents, _ in cents }
        #expect(reasons.first(where: { $0.id == "income" })?.cents == 100_000)
        #expect(reasons.first(where: { $0.id == "spending" })?.cents == -25_000)
        #expect(reasons.first(where: { $0.id == "remainder" }) == nil)
    }
}
