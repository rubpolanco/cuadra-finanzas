import Foundation
import Testing
@testable import Cuadra

@Suite(.serialized) @MainActor
struct NetWorthStoreTests {
    private func account(_ cents: Int, _ cur: String = "DOP") -> Account { Account(id: UUID().uuidString, name: "A", institution: "B", accountType: "checking", currency: cur, balanceCents: cents, lastFour: nil, origin: "manual") }
    private func debt(_ cents: Int) -> Debt { Debt(id: UUID().uuidString, name: "D", debtType: "loan", currency: "DOP", originalCents: cents, currentCents: cents, apr: 0, minimumCents: 0, dueDay: nil, closingDay: nil) }
    private func store() -> Store {
        let s = Store(); s.isDemo = true
        s.accounts = [account(123_456), account(1_003, "USD"), account(-9_999)]
        s.debts = [debt(40_001), debt(7)]
        return s
    }

    @Test func noAssetsKeepsTheOldNetWorthEverywhere() {
        let s = store()
        #expect(s.netWorthShownBase == s.netWorthBase)
        #expect(s.wealthBreakdown().totalCents == Cents.clamped(s.netWorthBase * 100))
        #expect(s.wealthBreakdown().assets.totalCents == 0)
        var d = s.askData()
        #expect(AskMath.netWorthCents(d) == AskMath.accountsCents(d) - AskMath.debtsCents(d))
        d.assetsCents = 0
        #expect(AskMath.netWorthCents(d) == AskMath.accountsCents(d) - AskMath.debtsCents(d))
    }

    @Test func assetsAndValuationsFeedTheTotal() throws {
        let s = store()
        let before = s.wealthBreakdown().totalCents
        func usd(_ cents: Double) -> Int { Cents.clamped(s.converted(cents, from: "USD")) }
        let asset = Asset(id: "a1", name: "  Fondo  ", kind: .investment, currency: "USD", notes: "  ", costBasisCents: 5_000)
        #expect(s.saveAsset(asset, valueCents: 10_000, on: "2026-01-15"))
        #expect(s.wealth.assets.first?.name == "Fondo")
        #expect(s.wealth.assets.first?.notes == nil)
        #expect(s.wealthBreakdown().totalCents == before + usd(10_000))
        #expect(s.netWorthShownBase == Double(before + usd(10_000)) / 100)
        // A newer value replaces the old one in the total; the same day replaces the row.
        #expect(s.setValuation(assetId: "a1", on: "2026-02-01", valueCents: 20_000))
        #expect(s.setValuation(assetId: "a1", on: "2026-02-01", valueCents: 30_000))
        #expect(s.wealth.valuations.count == 2)
        #expect(s.wealthBreakdown().assets.totalCents == usd(30_000))
        s.deleteValuation(try #require(s.wealth.valuations.first { $0.date == "2026-02-01" }).id)
        #expect(s.wealthBreakdown().assets.totalCents == usd(10_000))
        s.deleteAsset("a1")
        #expect(s.wealth.assets.isEmpty && s.wealth.valuations.isEmpty)
        #expect(s.wealthBreakdown().totalCents == before)
    }

    @Test func badInputIsRefused() {
        let s = store()
        #expect(!s.saveAsset(Asset(id: "x", name: "   ", kind: .cash, currency: "DOP")))
        #expect(s.saveAsset(Asset(id: "y", name: "Casa", kind: .property, currency: "DOP")))
        #expect(!s.setValuation(assetId: "y", on: "2999-01-01", valueCents: 1))
        #expect(!s.setValuation(assetId: "y", on: "2026-02-30", valueCents: 1))
        #expect(!s.setValuation(assetId: "nope", on: "2026-01-01", valueCents: 1))
        #expect(s.setValuation(assetId: "y", on: "2026-01-01", valueCents: Int.max))
        #expect(s.wealth.valuations.first?.valueCents == 1_000_000_000_000_000)
    }

    @Test func missingRateAssetsStayOutAndTheNumberStaysIdentical() {
        let s = store()
        let before = s.wealthBreakdown().totalCents
        _ = s.saveAsset(Asset(id: "z", name: "Raro", kind: .other, currency: "ZZZ"), valueCents: 99_999, on: "2026-01-01")
        #expect(s.assetCurrenciesMissingRate == ["ZZZ"])
        #expect(s.wealthBreakdown().totalCents == before)
        #expect(s.wealthBreakdown().assets.notIncluded == ["ZZZ"])
    }

    @Test func fileRoundTripAndClear() throws {
        let uid = "test-\(UUID().uuidString)"
        let book = NetWorthBook(assets: [Asset(id: "a", name: "X", kind: .vehicle, currency: "DOP")], valuations: [Valuation(id: "v", assetId: "a", date: "2026-01-01", valueCents: 5)],
                                months: [NetWorthPoint(date: "2026-01-31", accountsNetCents: 1, assetsCents: 2)], latest: NetWorthPoint(date: "2026-02-03", accountsNetCents: 3, assetsCents: 4))
        #expect(Persistence.saveWealth(book, uid: uid))
        #expect(Persistence.loadWealth(uid: uid) == book)
        Persistence.clear(uid: uid)
        #expect(Persistence.loadWealth(uid: uid) == nil)
    }

    @Test func backupCarriesTheBookAndOldFilesDecode() throws {
        let book = NetWorthBook(assets: [Asset(id: "a", name: "X", kind: .crypto, currency: "USD", notes: "n", costBasisCents: 10)], valuations: [Valuation(id: "v", assetId: "a", date: "2026-01-01", valueCents: 5)],
                                months: [NetWorthPoint(date: "2026-01-31", accountsNetCents: 1, assetsCents: 2)], latest: nil)
        var b = Backup(createdAt: "2026-12-20T10:00:00Z", baseCurrency: "USD", country: "US", rates: [:], month: "2026-12", lastMonth: "2026-11")
        let plain = try JSONEncoder().encode(b)
        #expect(!String(decoding: plain, as: UTF8.self).contains("netWorth"))
        #expect(try #require(Backup.decode(plain)).netWorth == nil)
        b.netWorth = book
        let back = try #require(Backup.decode(try JSONEncoder().encode(b)))
        #expect(back == b)
        #expect(back.count == 3)
        // A restore adds to what is here instead of replacing it.
        let s = Store(); s.isDemo = true
        s.mergeWealth(NetWorthBook(assets: [Asset(id: "other", name: "O", kind: .cash, currency: "DOP")]))
        s.mergeWealth(book)
        #expect(Set(s.wealth.assets.map(\.id)) == ["other", "a"])
        #expect(s.wealth.months.count == 1)
    }

    @Test func recordingNeedsRealDataAndASignedInOrLocalStore() {
        let s = Store(); s.isDemo = true
        s.recordNetWorth()
        #expect(s.wealth.latest == nil) // demo never records
    }
}
