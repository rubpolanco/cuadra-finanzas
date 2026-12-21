import Foundation
import Testing
@testable import Cuadra

@Suite struct NetWorthTests {
    private let same: Aggregates.Convert = { amount, _ in amount }
    private let usd60: Aggregates.Convert = { amount, cur in cur == "USD" ? amount * 60 : amount }
    private func asset(_ id: String, _ kind: AssetKind = .investment, cur: String = "DOP", cost: Int? = nil) -> Asset { Asset(id: id, name: id, kind: kind, currency: cur, costBasisCents: cost) }
    private func val(_ id: String, _ asset: String, _ date: String, _ cents: Int) -> Valuation { Valuation(id: id, assetId: asset, date: date, valueCents: cents) }
    private func point(_ date: String, _ net: Int = 0, _ assets: Int = 0) -> NetWorthPoint { NetWorthPoint(date: date, accountsNetCents: net, assetsCents: assets) }

    @Test func aPointFromAFileWithHugeNumbersDoesNotTrap() {
        #expect(NetWorthPoint(date: "2026-01-31", accountsNetCents: Int.max, assetsCents: Int.max).totalCents == NetWorth.cap(Int.max))
        #expect(NetWorthPoint(date: "2026-01-31", accountsNetCents: Int.min, assetsCents: Int.min).totalCents == NetWorth.cap(Int.min))
    }

    // MARK: Days

    @Test func monthEndHandlesLeapYears() {
        #expect(NetWorth.monthEnd("2024-02") == "2024-02-29")
        #expect(NetWorth.monthEnd("2025-02") == "2025-02-28")
        #expect(NetWorth.monthEnd("2100-02") == "2100-02-28")
        #expect(NetWorth.monthEnd("2000-02") == "2000-02-29")
        #expect(NetWorth.monthEnd("2026-04") == "2026-04-30")
        #expect(NetWorth.monthEnd("2026-12") == "2026-12-31")
        #expect(NetWorth.monthEnd("2026-13") == nil)
    }
    @Test func daysAreValidatedStrictly() {
        #expect(NetWorth.isValidDay("2024-02-29"))
        #expect(!NetWorth.isValidDay("2025-02-29"))
        #expect(!NetWorth.isValidDay("2026-04-31"))
        #expect(!NetWorth.isValidDay("2026-4-1"))
        #expect(!NetWorth.isValidDay("+026-04-01"))
        #expect(!NetWorth.isValidDay(""))
    }
    @Test func shiftCrossesYears() {
        #expect(NetWorth.shift("2026-01", by: -1) == "2025-12")
        #expect(NetWorth.shift("2026-12", by: 1) == "2027-01")
        #expect(NetWorth.shift("2026-03", by: -14) == "2025-01")
    }

    // MARK: Valuations

    @Test func latestValuationPicksNewestDateAndLastStoredOnTies() {
        let vals = [val("1", "a", "2026-05-01", 100), val("2", "a", "2026-06-01", 200), val("3", "a", "2026-06-01", 250), val("4", "a", "2026-04-01", 50), val("5", "b", "2026-12-01", 999)]
        #expect(NetWorth.latestValuation(of: "a", in: vals)?.id == "3")
        #expect(NetWorth.latestValuation(of: "a", in: vals, asOf: "2026-05-31")?.id == "1")
        #expect(NetWorth.latestValuation(of: "a", in: vals, asOf: "2026-03-31") == nil)
        #expect(NetWorth.latestValuation(of: "zzz", in: vals) == nil)
    }

    // MARK: Totals

    @Test func noAssetsGivesExactlyTheOldNetWorth() {
        for (accounts, debts) in [(1_234.56, 200.10), (0.0, 0.0), (10.005, 0.001), (-50.5, 20.25), (123_456_789.99, 98_765.43)] {
            let net = accounts - debts
            let b = NetWorth.breakdown(accountsBase: accounts, netBase: net, book: NetWorthBook(), convert: same, missing: [])
            #expect(b.totalCents == Cents.clamped(net * 100))
            #expect(b.assets.totalCents == 0)
            #expect(b.accountsCents - b.debtsCents == b.accountsNetCents)
        }
    }
    @Test func assetsAddToTheAccountsNetAndGroupByKind() {
        let book = NetWorthBook(assets: [asset("a", .investment), asset("b", .property), asset("c", .investment)],
                                valuations: [val("1", "a", "2026-01-01", 10_000), val("2", "a", "2026-06-01", 12_000), val("3", "b", "2026-02-01", 50_000), val("4", "c", "2026-03-01", 3_000)])
        let b = NetWorth.breakdown(accountsBase: 1_000, netBase: 800, book: book, convert: same, missing: [])
        #expect(b.assets.totalCents == 65_000)
        #expect(b.assets.byKind.map(\.kind) == [.property, .investment])
        #expect(b.assets.byKind.map(\.cents) == [50_000, 15_000])
        #expect(b.totalCents == 80_000 + 65_000)
    }
    @Test func assetWithoutValuationCountsNothing() {
        #expect(NetWorth.assets([asset("a")], [], convert: same, missing: []).totalCents == 0)
    }
    @Test func foreignAssetsConvertOnceInCents() {
        let r = NetWorth.assets([asset("a", cur: "USD"), asset("b")], [val("1", "a", "2026-01-01", 1_050), val("2", "b", "2026-01-01", 500)], convert: usd60, missing: [])
        #expect(r.totalCents == 63_500)
    }
    @Test func missingRateAssetsAreLeftOutAndNamed() {
        let r = NetWorth.assets([asset("a", cur: "XYZ"), asset("b", cur: "ABC"), asset("c")], [val("1", "a", "2026-01-01", 9_999), val("2", "b", "2026-01-01", 1), val("3", "c", "2026-01-01", 700)], convert: same, missing: ["XYZ", "ABC"])
        #expect(r.totalCents == 700)
        #expect(r.notIncluded == ["ABC", "XYZ"])
    }
    @Test func zeroAndNegativeValuesAreSummedAsTyped() {
        let r = NetWorth.assets([asset("a"), asset("b", .other)], [val("1", "a", "2026-01-01", 0), val("2", "b", "2026-01-01", -2_500)], convert: same, missing: [])
        #expect(r.totalCents == -2_500)
        #expect(r.byKind.map(\.cents) == [0, -2_500])
    }
    @Test func hugeValuesAreClamped() {
        let r = NetWorth.assets([asset("a"), asset("b")], [val("1", "a", "2026-01-01", Int.max), val("2", "b", "2026-01-01", Int.max)], convert: same, missing: [])
        #expect(r.totalCents == 1_000_000_000_000_000)
        let rate: Aggregates.Convert = { amount, _ in amount * 1e12 }
        #expect(NetWorth.assets([asset("a")], [val("1", "a", "2026-01-01", 1_000_000_000)], convert: rate, missing: []).totalCents == Cents.clamped(1e21))
        let b = NetWorth.breakdown(accountsBase: .nan, netBase: .infinity, book: NetWorthBook(), convert: same, missing: [])
        #expect(b.totalCents == 1_000_000_000_000_000)
    }

    // MARK: Gain

    @Test func gainAndLossInCents() {
        let up = NetWorth.gain(of: asset("a", cost: 10_000), [val("1", "a", "2026-01-01", 12_345)])
        #expect(up == NetWorth.Gain(costCents: 10_000, valueCents: 12_345))
        #expect(up?.gainCents == 2_345)
        #expect(up?.percentTenths == 235) // 23.45% rounds to 23.5%
        let down = NetWorth.gain(of: asset("a", cost: 10_000), [val("1", "a", "2026-01-01", 7_654)])
        #expect(down?.gainCents == -2_346)
        #expect(down?.percentTenths == -235) // half away from zero
    }
    @Test func percentRoundsHalfAwayFromZeroInTenths() {
        #expect(NetWorth.ratioTenths(1, 3) == 333)
        #expect(NetWorth.ratioTenths(-1, 3) == -333)
        #expect(NetWorth.ratioTenths(1, 8) == 125)
        #expect(NetWorth.ratioTenths(1, 16) == 63)
    }
    @Test func gainNeedsCostAndValuation() {
        #expect(NetWorth.gain(of: asset("a"), [val("1", "a", "2026-01-01", 1)]) == nil)
        #expect(NetWorth.gain(of: asset("a", cost: 100), []) == nil)
        #expect(NetWorth.gain(of: asset("a", cost: 0), [val("1", "a", "2026-01-01", 500)])?.percentTenths == nil)
        #expect(NetWorth.gain(of: asset("a", cost: 0), [val("1", "a", "2026-01-01", 500)])?.gainCents == 500)
    }

    // MARK: Snapshots

    @Test func sameDayReplacesLatestAndChangesNothingElse() {
        var book = NetWorthBook()
        #expect(NetWorth.record(&book, today: "2026-12-05", accountsNetCents: 100, assetsCents: 50))
        #expect(!NetWorth.record(&book, today: "2026-12-05", accountsNetCents: 100, assetsCents: 50))
        #expect(NetWorth.record(&book, today: "2026-12-05", accountsNetCents: 120, assetsCents: 50))
        #expect(book.latest?.totalCents == 170)
        #expect(book.months.isEmpty)
    }
    @Test func newMonthFreezesTheLastValueOfTheOldOne() {
        var book = NetWorthBook()
        NetWorth.record(&book, today: "2026-11-03", accountsNetCents: 100, assetsCents: 0)
        NetWorth.record(&book, today: "2026-11-29", accountsNetCents: 150, assetsCents: 0)
        NetWorth.record(&book, today: "2026-12-01", accountsNetCents: 200, assetsCents: 0)
        #expect(book.months == [point("2026-11-29", 150)])
        #expect(book.latest == point("2026-12-01", 200))
    }
    @Test func closedMonthsAreNeverRewritten() {
        var book = NetWorthBook(months: [point("2026-11-30", 111)], latest: point("2026-11-30", 999))
        NetWorth.record(&book, today: "2026-12-02", accountsNetCents: 5, assetsCents: 0)
        #expect(book.months == [point("2026-11-30", 111)])
        NetWorth.record(&book, today: "2027-01-01", accountsNetCents: 7, assetsCents: 0)
        #expect(book.months.map(\.date) == ["2026-11-30", "2026-12-02"])
    }
    @Test func clockMovedBackOrBadDateChangesNothing() {
        var book = NetWorthBook(latest: point("2026-12-10", 5))
        let copy = book
        #expect(!NetWorth.record(&book, today: "2026-12-09", accountsNetCents: 1, assetsCents: 1))
        #expect(!NetWorth.record(&book, today: "2026-02-30", accountsNetCents: 1, assetsCents: 1))
        #expect(book == copy)
    }
    @Test func leapDayAndYearBoundaryClose() {
        var book = NetWorthBook()
        NetWorth.record(&book, today: "2024-02-29", accountsNetCents: 10, assetsCents: 0)
        NetWorth.record(&book, today: "2024-03-01", accountsNetCents: 20, assetsCents: 0)
        #expect(book.months == [point("2024-02-29", 10)])
        NetWorth.record(&book, today: "2024-12-31", accountsNetCents: 30, assetsCents: 0)
        NetWorth.record(&book, today: "2025-01-01", accountsNetCents: 40, assetsCents: 0)
        #expect(book.months.map(\.date) == ["2024-02-29", "2024-03-01", "2024-12-31"])
        #expect(!NetWorth.record(&book, today: "2025-02-29", accountsNetCents: 1, assetsCents: 1))
    }

    // MARK: Timeline

    @Test func timelineJoinsRecordedMonthsWithToday() {
        let book = NetWorthBook(months: [point("2026-10-31", 100), point("2026-11-30", 200)], latest: point("2026-12-05", 250))
        let t = NetWorth.timeline(book, today: "2026-12-20", current: point("", 300, 0), convert: same, missing: [])
        #expect(t.map(\.month) == ["2026-10", "2026-11", "2026-12"])
        #expect(t.map(\.totalCents) == [100, 200, 300])
        #expect(t.last?.date == "2026-12-20")
    }
    @Test func monthsBeforeTheFirstRecordComeFromValuationsAsAssetsOnly() {
        let book = NetWorthBook(assets: [asset("a")], valuations: [val("1", "a", "2026-08-15", 1_000), val("2", "a", "2026-10-02", 2_000)], months: [point("2026-11-30", 500, 2_000)])
        let t = NetWorth.timeline(book, today: "2026-12-20", current: point("", 600, 2_000), convert: same, missing: [])
        #expect(t.map(\.month) == ["2026-08", "2026-09", "2026-10", "2026-11", "2026-12"])
        #expect(t.map(\.assetsOnly) == [true, true, true, false, false])
        #expect(t.map(\.totalCents) == [1_000, 1_000, 2_000, 2_500, 2_600])
    }
    @Test func windowKeepsTheLastMonthsAndAllKeepsEverything() {
        let pts = (1...12).map { NetWorth.TimelinePoint(month: String(format: "2026-%02d", $0), date: String(format: "2026-%02d-28", $0), totalCents: $0, assetsOnly: false) }
        #expect(NetWorth.window(pts, .m3, today: "2026-12-20").map(\.month) == ["2026-10", "2026-11", "2026-12"])
        #expect(NetWorth.window(pts, .m6, today: "2026-12-20").count == 6)
        #expect(NetWorth.window(pts, .m12, today: "2026-12-20").count == 12)
        #expect(NetWorth.window(pts, .all, today: "2026-12-20").count == 12)
    }
    @Test func changeComparesWithLastMonthOnly() {
        func p(_ m: String, _ c: Int, _ only: Bool = false) -> NetWorth.TimelinePoint { .init(month: m, date: m + "-28", totalCents: c, assetsOnly: only) }
        #expect(NetWorth.change([p("2026-11", 10_000), p("2026-12", 12_345)], today: "2026-12-20") == NetWorth.Change(cents: 2_345, percentTenths: 235))
        #expect(NetWorth.change([p("2026-10", 10_000), p("2026-12", 12_345)], today: "2026-12-20") == nil)
        #expect(NetWorth.change([p("2026-11", 100, true), p("2026-12", 200)], today: "2026-12-20") == nil)
        #expect(NetWorth.change([p("2026-11", 0), p("2026-12", 200)], today: "2026-12-20") == NetWorth.Change(cents: 200, percentTenths: nil))
        #expect(NetWorth.change([p("2026-11", -1_000), p("2026-12", -500)], today: "2026-12-20")?.percentTenths == 500)
        #expect(NetWorth.change([p("2026-12", 5)], today: "2026-12-20") == nil)
    }
    @Test func editingAValuationReprices_ClosedMonthsFromThatMonthOnly() {
        var book = NetWorthBook(assets: [asset("a")], valuations: [val("1", "a", "2026-09-10", 1_000), val("2", "a", "2026-10-10", 9_999)],
                                months: [point("2026-08-31", 5, 0), point("2026-09-30", 5, 1_000), point("2026-10-31", 5, 1_000)])
        NetWorth.revalue(&book, from: "2026-10-10", convert: same, missing: [])
        #expect(book.months.map(\.assetsCents) == [0, 1_000, 9_999])
        #expect(book.months.map(\.accountsNetCents) == [5, 5, 5])
    }
    @Test func mergeKeepsClosedMonthsAndNewerLatest() {
        let old = NetWorthBook(assets: [asset("a")], months: [point("2026-10-31", 1)], latest: point("2026-12-01", 3))
        let new = NetWorthBook(assets: [Asset(id: "a", name: "renamed", kind: .cash, currency: "DOP"), asset("b")], months: [point("2026-10-20", 99), point("2026-09-30", 7)], latest: point("2026-11-01", 4))
        let m = NetWorth.merged(old, new)
        #expect(m.assets.count == 2 && m.assets.first?.name == "renamed")
        #expect(m.months == [point("2026-09-30", 7), point("2026-10-31", 1)])
        #expect(m.latest?.date == "2026-12-01")
    }

    // MARK: Codable

    @Test func bookDecodesFromAnEmptyObjectAndUnknownKinds() throws {
        let empty = try JSONDecoder().decode(NetWorthBook.self, from: Data("{}".utf8))
        #expect(empty.isEmpty)
        let json = #"{"assets":[{"id":"a","name":"X","kind":"spaceship","currency":"DOP"}]}"#
        #expect(try JSONDecoder().decode(NetWorthBook.self, from: Data(json.utf8)).assets.first?.kind == .other)
    }
}
