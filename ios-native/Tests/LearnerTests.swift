import Testing
import Foundation
@testable import Cuadra

/// Synthetic data only.
struct LearnerTests {
    private func tx(_ merchant: String, _ category: String, _ cents: Int = -1000) -> Tx {
        Tx(id: nil, merchant: merchant, category: category, accountName: "Test", amountCents: cents, currency: "DOP", occurredOn: "2026-01-05", reviewed: true, tags: nil)
    }

    @Test func exactMerchantUsesMostFrequentCategory() {
        let history = [tx("Cafe Sol", "Alimentación"), tx("Cafe Sol", "Alimentación"), tx("Cafe Sol", "Vida y ocio")]
        #expect(Learner.suggest(merchant: "cafe sol", income: false, history: history) == Learner.Suggestion(category: "Alimentación", confidence: 1))
    }

    @Test func singlePastEntryIsEnoughForExactMatch() {
        #expect(Learner.suggest(merchant: "Gym Norte", income: false, history: [tx("Gym Norte", "Salud")])?.category == "Salud")
    }

    @Test func sharedWordNeedsTwoSupportingEntries() {
        let one = [tx("Colmado Pepe", "Alimentación")]
        #expect(Learner.suggest(merchant: "Colmado Luis", income: false, history: one) == nil)
        let two = one + [tx("Colmado Ana", "Alimentación")]
        #expect(Learner.suggest(merchant: "Colmado Luis", income: false, history: two)?.category == "Alimentación")
    }

    @Test func splitVoteBelowSixtyPercentGivesNothing() {
        let history = [tx("Tienda A", "Hogar"), tx("Tienda B", "Hogar"), tx("Tienda C", "Vida y ocio"), tx("Tienda D", "Vida y ocio")]
        #expect(Learner.suggest(merchant: "Tienda Z", income: false, history: history) == nil)
    }

    @Test func accentsAndCaseAreIgnored() {
        #expect(Learner.suggest(merchant: "FARMACIA CARMEN", income: false, history: [tx("Farmacía Carmen", "Salud")])?.category == "Salud")
    }

    @Test func incomeAndExpenseHistoriesStaySeparate() {
        let history = [tx("Cliente Uno", "Ingresos", 500000)]
        #expect(Learner.suggest(merchant: "Cliente Uno", income: false, history: history) == nil)
        #expect(Learner.suggest(merchant: "Cliente Uno", income: true, history: history)?.category == "Ingresos")
    }

    @Test func shortOrEmptyTextGivesNothing() {
        #expect(Learner.suggest(merchant: "  ", income: false, history: [tx("A", "Hogar")]) == nil)
        #expect(Learner.suggest(merchant: "ab", income: false, history: [tx("ab", "Hogar")]) == nil)
    }
}
