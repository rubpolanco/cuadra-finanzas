import Foundation
import Testing
@testable import Cuadra

/// Synthetic data only.
@Suite struct ReportRunnerTests {
    private func date(_ text: String) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let p = DayMath.parse(text)!
        return calendar.date(from: DateComponents(year: p.year, month: p.month, day: p.day, hour: 12))!
    }
    private func tx(_ merchant: String, _ category: String, _ cents: Int, _ day: String, account: String = "Efectivo", currency: String = "DOP", splits: [Split]? = nil) -> Tx {
        Tx(id: UUID().uuidString, merchant: merchant, category: category, accountName: account, amountCents: cents, currency: currency, occurredOn: day, reviewed: true, tags: nil, splits: splits)
    }
    private let same: (Int, String) -> Int? = { cents, _ in cents }
    private func run(_ q: ReportQuery, _ txs: [Tx], transfers: [ReportTransfer] = [], today: String = "2026-11-15", convert: ((Int, String) -> Int?)? = nil) -> ReportResult {
        ReportRunner.run(q, today: date(today), transactions: txs, transfers: transfers, convert: convert ?? same)
    }
    private var sample: [Tx] {
        [tx("Empresa", "Ingresos", 1_000_000, "2026-11-01"), tx("Super", "Alimentación", -300_000, "2026-11-05"), tx("Renta", "Vivienda", -400_000, "2026-11-06"),
         tx("Super", "Alimentación", -200_000, "2026-10-05"), tx("Cine", "Ocio", -100_000, "2026-11-20", account: "Visa")]
    }

    // MARK: periods

    @Test func customRangeIsSeededFromThisMonthSoPickersAndReportAgree() {
        var q = ReportQuery(); q.range = .custom
        q.customTo = "2026-11-10"
        q.seedCustomDays(today: date("2026-11-15"))
        #expect(q.customFrom == "2026-11-01" && q.customTo == "2026-11-10")
        #expect(q.bounds(today: date("2026-11-15")) == ("2026-11-01", "2026-11-10"))
        var other = ReportQuery(); other.seedCustomDays(today: date("2026-11-15"))
        #expect(other.customFrom.isEmpty && other.customTo.isEmpty)
    }

    @Test func monthBoundsAndLeapYears() {
        #expect(ReportRange.thisMonth.bounds(today: date("2028-02-10")) == ("2028-02-01", "2028-02-29"))
        #expect(ReportRange.thisMonth.bounds(today: date("2027-02-10")) == ("2027-02-01", "2027-02-28"))
        #expect(ReportRange.lastMonth.bounds(today: date("2028-03-01")) == ("2028-02-01", "2028-02-29"))
        #expect(ReportRange.lastMonth.bounds(today: date("2026-01-31")) == ("2025-12-01", "2025-12-31"))
    }

    @Test func rollingAndYearBounds() {
        #expect(ReportRange.last3Months.bounds(today: date("2026-02-15")) == ("2025-12-01", "2026-02-28"))
        #expect(ReportRange.last6Months.bounds(today: date("2026-11-15")) == ("2026-06-01", "2026-11-30"))
        #expect(ReportRange.thisYear.bounds(today: date("2026-12-31")) == ("2026-01-01", "2026-12-31"))
        #expect(ReportRange.lastYear.bounds(today: date("2026-01-01")) == ("2025-01-01", "2025-12-31"))
    }

    @Test func customRangeIsOrderedAndValidated() {
        #expect(ReportRange.custom.bounds(today: date("2026-11-15"), customFrom: "2026-03-10", customTo: "2026-02-01") == ("2026-02-01", "2026-03-10"))
        #expect(ReportRange.custom.bounds(today: date("2026-11-15"), customFrom: "nope", customTo: "2026-02-01") == ("2026-11-01", "2026-11-30"))
        #expect(ReportRange.custom.bounds(today: date("2026-11-15"), customFrom: "2026-02-30", customTo: "2026-03-01") == ("2026-11-01", "2026-11-30"))
    }

    @Test func rangeIsInclusiveAtBothEnds() {
        let txs = [tx("a", "X", -100, "2026-10-31"), tx("b", "X", -200, "2026-11-01"), tx("c", "X", -400, "2026-11-30"), tx("d", "X", -800, "2026-12-01")]
        let r = run(ReportQuery(), txs)
        #expect(r.expenseCents == 600 && r.transactionCount == 2)
    }

    @Test func dayMathWeeksAndOrdinals() {
        #expect(DayMath.weekStart("2026-11-15") == "2026-11-09")   // Sunday belongs to the week that began Monday the 9th
        #expect(DayMath.weekStart("2026-11-09") == "2026-11-09")
        #expect(DayMath.weekStart("2026-01-01") == "2025-12-29")
        #expect(DayMath.weekStart("2028-03-01") == "2028-02-28")
        #expect(DayMath.string(ordinal: DayMath.ordinal(2028, 2, 29)) == "2028-02-29")
        #expect(DayMath.parse("2026-13-01") == nil && DayMath.parse("2026-1-01") == nil && DayMath.parse("2026-11-15T10:00:00Z")?.day == 15)
    }

    // MARK: grouping

    @Test func groupsByCategoryLargestFirst() {
        var q = ReportQuery(); q.range = .thisMonth
        let r = run(q, sample)
        #expect(r.rows.map(\.key) == ["Vivienda", "Alimentación", "Ocio"])
        #expect(r.rows.map(\.expenseCents) == [400_000, 300_000, 100_000])
        #expect(r.expenseCents == 800_000 && r.incomeCents == 0)
    }

    @Test func groupsByMerchantAccountMonthAndWeek() {
        var q = ReportQuery(); q.range = .last3Months; q.kind = .both
        q.groupBy = .merchant
        #expect(run(q, sample).rows.first { $0.key == "Super" }?.count == 2)
        q.groupBy = .account
        #expect(Set(run(q, sample).rows.map(\.key)) == ["Efectivo", "Visa"])
        q.groupBy = .month; q.sort = .name
        let months = run(q, sample).rows
        #expect(months.map(\.key) == ["2026-10", "2026-11"])
        #expect(months[1].incomeCents == 1_000_000 && months[1].expenseCents == 800_000)
    }

    @Test func weekRowsMatchTheMondayOfEachTransaction() {
        var q = ReportQuery(); q.range = .thisMonth; q.groupBy = .week; q.sort = .name
        #expect(run(q, sample).rows.map(\.key) == ["2026-11-02", "2026-11-16"])
    }

    @Test func sortsSmallestFirst() {
        var q = ReportQuery(); q.sort = .smallest
        #expect(run(q, sample).rows.map(\.key) == ["Ocio", "Alimentación", "Vivienda"])
    }

    // MARK: filters, kinds, refunds

    @Test func filtersByAccountAndCategory() {
        var q = ReportQuery(); q.accounts = ["Visa"]
        #expect(run(q, sample).rows.map(\.key) == ["Ocio"])
        q = ReportQuery(); q.categories = ["Vivienda", "Ocio"]
        #expect(run(q, sample).expenseCents == 500_000)
    }

    @Test func incomeVersusExpense() {
        var q = ReportQuery(); q.kind = .income
        var r = run(q, sample)
        #expect(r.incomeCents == 1_000_000 && r.expenseCents == 0 && r.totalCents == 1_000_000)
        q.kind = .both
        r = run(q, sample)
        #expect(r.netCents == 200_000 && r.totalCents == 200_000)
    }

    @Test func refundCountsAsIncomeLikeTheRestOfTheApp() {
        let txs = [tx("Super", "Alimentación", -300_000, "2026-11-05"), tx("Super", "Alimentación", 50_000, "2026-11-06")]
        var q = ReportQuery(); q.kind = .both
        let r = run(q, txs)
        #expect(r.expenseCents == 300_000 && r.incomeCents == 50_000)
        #expect(Aggregates.totals(txs) { amount, _ in amount }.spent == 3_000)
    }

    // MARK: transfers

    @Test func transfersAreLeftOutUnlessAskedAndNeverMixedIntoTotals() {
        let moves = [ReportTransfer(date: "2026-11-10", cents: 250_000, currency: "DOP", from: "Efectivo", to: "Visa"),
                     ReportTransfer(date: "2026-10-10", cents: 999, currency: "DOP", from: "Efectivo", to: "Visa")]
        var q = ReportQuery()
        #expect(run(q, sample, transfers: moves).transferCount == 0)
        q.includeTransfers = true
        let r = run(q, sample, transfers: moves)
        #expect(r.transferCents == 250_000 && r.transferCount == 1 && r.expenseCents == 800_000)
        q.accounts = ["Banco"]
        #expect(run(q, sample, transfers: moves).transferCount == 0)
    }

    // MARK: currency

    @Test func convertsToTheBaseAndListsMissingRates() {
        let txs = [tx("a", "X", -10_000, "2026-11-05", currency: "USD"), tx("b", "X", -5_000, "2026-11-05"), tx("c", "X", -7_000, "2026-11-05", currency: "XYZ")]
        let convert = ReportRunner.converter(base: "DOP", rates: ["DOP": 1, "USD": 60.5])
        let r = run(ReportQuery(), txs, convert: convert)
        #expect(r.expenseCents == 605_000 + 5_000)
        #expect(r.missingCurrencies == ["XYZ"] && r.excludedCount == 1 && r.transactionCount == 2)
    }

    @Test func converterRoundsAndTreatsBadRatesAsMissing() {
        let convert = ReportRunner.converter(base: "DOP", rates: ["USD": 60.555, "BAD": 0])
        #expect(convert(1, "USD") == 61 && convert(100, "DOP") == 100 && convert(1, "BAD") == nil && convert(1, "EUR") == nil)
    }

    // MARK: splits, empty, big

    @Test func splitPartsCountInTheirOwnCategories() {
        let split = tx("Mercado", "Alimentación", -100_000, "2026-11-05", splits: [Split(category: "Alimentación", amount: 600), Split(category: "Hogar", amount: 400)])
        var q = ReportQuery(); q.groupBy = .category
        let r = run(q, [split])
        #expect(r.rows.map(\.key) == ["Alimentación", "Hogar"] && r.rows.map(\.expenseCents) == [60_000, 40_000])
        #expect(r.expenseCents == 100_000 && r.transactionCount == 1)
        q.groupBy = .merchant
        let m = run(q, [split])
        #expect(m.rows.count == 1 && m.rows[0].expenseCents == 100_000 && m.rows[0].count == 1)
        q.categories = ["Hogar"]
        #expect(run(q, [split]).expenseCents == 40_000)
    }

    @Test func emptyDataGivesAnEmptyResult() {
        let r = run(ReportQuery(), [])
        #expect(r.isEmpty && r.rows.isEmpty && r.totalCents == 0 && r.missingCurrencies.isEmpty)
        #expect(run(ReportQuery(), [tx("a", "X", -100, "garbage")]).isEmpty)
    }

    @Test func tenThousandTransactionsAddUp() {
        var txs: [Tx] = []
        for i in 0..<10_000 { txs.append(tx("M\(i % 50)", "C\(i % 12)", -(i % 997 + 1), String(format: "2026-11-%02d", i % 28 + 1))) }
        let expected = txs.reduce(0) { $0 - $1.amountCents }
        let started = Date()
        var q = ReportQuery(); q.groupBy = .merchant
        let r = run(q, txs)
        #expect(r.expenseCents == expected && r.transactionCount == 10_000 && r.rows.count == 50)
        #expect(Date().timeIntervalSince(started) < 2)
    }

    @Test func queryAndPresetRoundTrip() throws {
        var q = ReportQuery(); q.range = .custom; q.customFrom = "2026-01-01"; q.customTo = "2026-03-01"; q.accounts = ["Visa"]; q.groupBy = .week; q.includeTransfers = true
        let saved = SavedReport(id: "r1", name: "Trimestre, \"Visa\"", query: q)
        let back = try JSONDecoder().decode([SavedReport].self, from: JSONEncoder().encode([saved]))
        #expect(back == [saved])
    }
}
