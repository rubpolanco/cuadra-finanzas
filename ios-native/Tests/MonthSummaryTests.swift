import Foundation
import Testing
@testable import Cuadra

/// Synthetic data only.
@Suite struct MonthSummaryTests {
    private let id: Aggregates.Convert = { amount, _ in amount }
    private func tx(_ merchant: String, _ category: String, _ amount: Int, _ date: String) -> Tx {
        Tx(id: UUID().uuidString, merchant: merchant, category: category, accountName: "Efectivo", amountCents: amount * 100, currency: "DOP", occurredOn: date, reviewed: true, tags: nil)
    }
    private var sample: [Tx] {
        [tx("Empresa", "Ingresos", 10_000, "2026-11-01"), tx("Super", "Alimentación", -3_000, "2026-11-05"), tx("Renta", "Vivienda", -4_000, "2026-11-06"),
         tx("Cine", "Ocio", -1_000, "2026-11-20"), tx("Super", "Alimentación", -2_000, "2026-10-05")]
    }

    @Test func totalsAndSavings() {
        let s = MonthSummary.make(sample, month: "2026-11", previous: "2026-10", convert: id)
        #expect(s.income == 10_000 && s.spent == 8_000 && s.saved == 2_000)
        #expect(s.savingsRate == 20)
        #expect(s.count == 4)
    }

    @Test func spendingChangeAgainstThePreviousMonth() {
        #expect(MonthSummary.make(sample, month: "2026-11", previous: "2026-10", convert: id).spendingChange == 300)
        #expect(MonthSummary.make(sample, month: "2026-10", previous: "2026-09", convert: id).spendingChange == nil)
    }

    @Test func topCategoriesAreRankedWithShares() {
        let s = MonthSummary.make(sample, month: "2026-11", previous: "2026-10", convert: id)
        #expect(s.topCategories.map(\.name) == ["Vivienda", "Alimentación", "Ocio"])
        #expect(s.topCategories.map(\.share) == [50, 38, 13])
    }

    @Test func biggestExpenseIsTheLargestOutflow() {
        #expect(MonthSummary.make(sample, month: "2026-11", previous: "2026-10", convert: id).biggest == .init(merchant: "Renta", amount: 4_000))
    }

    @Test func anEmptyMonthIsEmptyWithNoRates() {
        let s = MonthSummary.make(sample, month: "2026-09", previous: "2026-08", convert: id)
        #expect(s.isEmpty && s.savingsRate == nil && s.biggest == nil && s.topCategories.isEmpty)
    }

    @Test func overspendingGivesANegativeSavedAmount() {
        let s = MonthSummary.make([tx("A", "Ocio", 1_000, "2026-11-01"), tx("B", "Ocio", -3_000, "2026-11-02")], month: "2026-11", previous: "2026-10", convert: id)
        #expect(s.saved == -2_000 && s.savingsRate == -200)
    }

    @Test func noteDatesAreNineAmOnTheFirstAndInTheFuture() throws {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 12)))
        let dates = MonthSummary.fireDates(after: now, months: 3, calendar: calendar)
        #expect(dates.count == 3)
        let parts = dates.map { calendar.dateComponents([.year, .month, .day, .hour], from: $0) }
        #expect(parts.map(\.day) == [1, 1, 1] && parts.map(\.hour) == [9, 9, 9])
        #expect(parts.map(\.month) == [1, 2, 3] && parts.first?.year == 2027)
    }

    @Test func thisMonthsFirstIsNeverIncluded() throws {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 8)))
        let first = try #require(MonthSummary.fireDates(after: now, months: 1, calendar: calendar).first)
        #expect(calendar.component(.month, from: first) == 2)
    }
}
