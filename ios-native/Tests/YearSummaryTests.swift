import Foundation
import Testing
@testable import Cuadra

/// Synthetic data only.
@Suite struct YearSummaryTests {
    private let same: (Int, String) -> Int? = { cents, _ in cents }
    private func tx(_ merchant: String, _ category: String, _ cents: Int, _ day: String, tags: [String]? = nil, currency: String = "DOP", splits: [Split]? = nil) -> Tx {
        Tx(id: UUID().uuidString, merchant: merchant, category: category, accountName: "Efectivo", amountCents: cents, currency: currency, occurredOn: day, reviewed: true, tags: tags, splits: splits)
    }
    private var sample: [Tx] {
        [tx("Empresa", "Ingresos", 1_000_000, "2026-01-15"), tx("Empresa", "Ingresos", 1_000_000, "2026-12-31"),
         tx("Super", "Alimentación", -300_000, "2026-03-05"), tx("Renta", "Vivienda", -800_000, "2026-03-06"),
         tx("Super", "Alimentación", -200_000, "2026-12-31"), tx("Brindis", "Ocio", -999_999, "2025-12-31"), tx("Cine", "Ocio", -999_999, "2027-01-01")]
    }

    @Test func totalsAndBoundariesAtTheYearEnds() {
        let s = YearSummary.make(year: 2026, transactions: sample, convert: same)
        #expect(s.year == 2026 && s.incomeCents == 2_000_000 && s.expenseCents == 1_300_000 && s.savedCents == 700_000)
        #expect(s.savingsRate == 35)
        #expect(s.transactionCount == 5)
    }

    @Test func monthByMonthHasTwelveEntries() {
        let s = YearSummary.make(year: 2026, transactions: sample, convert: same)
        #expect(s.months.count == 12 && s.months.map(\.month) == Array(1...12))
        #expect(s.months[0].incomeCents == 1_000_000 && s.months[2].expenseCents == 1_100_000 && s.months[11].incomeCents == 1_000_000 && s.months[11].expenseCents == 200_000)
        #expect(s.months[5].incomeCents == 0)
    }

    @Test func topCategoriesMerchantsAndBiggest() {
        let s = YearSummary.make(year: 2026, transactions: sample, convert: same)
        #expect(s.topCategories.map(\.name) == ["Vivienda", "Alimentación"] && s.topCategories.map(\.share) == [62, 38])
        #expect(s.topMerchants.map(\.name) == ["Renta", "Super"] && s.topMerchants[1].cents == 500_000)
        #expect(s.biggest.map(\.merchant) == ["Renta", "Super", "Super"] && s.biggest[0].cents == 800_000)
    }

    @Test func deductibleByTagAndByChosenCategory() {
        let txs = [tx("Médico", "Salud", -100_000, "2026-04-01", tags: ["Deducible"]), tx("Colegio", "Educación", -400_000, "2026-05-01"),
                   tx("Cine", "Ocio", -50_000, "2026-06-01"), tx("Médico", "Educación", -10_000, "2026-07-01", tags: ["deducible"])]
        let s = YearSummary.make(year: 2026, transactions: txs, deductibleCategories: ["Educación"], convert: same)
        #expect(s.deductible.totalCents == 510_000 && s.deductible.count == 3)
        #expect(s.deductible.byCategory.map(\.name) == ["Educación", "Salud"])
        #expect(YearSummary.make(year: 2026, transactions: txs, convert: same).deductible.totalCents == 110_000)
    }

    @Test func deductibleCategoryCountsOnlyItsSplitPart() {
        let split = tx("Mercado", "Alimentación", -100_000, "2026-04-01", splits: [Split(category: "Alimentación", amount: 600), Split(category: "Salud", amount: 400)])
        let s = YearSummary.make(year: 2026, transactions: [split], deductibleCategories: ["Salud"], convert: same)
        #expect(s.deductible.totalCents == 40_000 && s.deductible.count == 1)
    }

    @Test func missingRatesAreListedAndLeftOut() {
        let txs = [tx("a", "X", -10_000, "2026-02-01", currency: "XYZ"), tx("b", "X", -5_000, "2026-02-01")]
        let s = YearSummary.make(year: 2026, transactions: txs, convert: ReportRunner.converter(base: "DOP", rates: ["DOP": 1]))
        #expect(s.expenseCents == 5_000 && s.missingCurrencies == ["XYZ"] && s.excludedCount == 1 && s.biggest.count == 1)
    }

    @Test func emptyYear() {
        let s = YearSummary.make(year: 2026, transactions: [], convert: same)
        #expect(s.isEmpty && s.savingsRate == nil && s.months.count == 12 && s.topCategories.isEmpty && s.biggest.isEmpty)
    }

    @Test func leapYearFebruary29Counts() {
        let s = YearSummary.make(year: 2028, transactions: [tx("a", "X", -100, "2028-02-29"), tx("b", "X", -100, "2028-03-01")], convert: same)
        #expect(s.months[1].expenseCents == 100 && s.months[2].expenseCents == 100)
    }
}
