import Foundation
import Testing
@testable import Cuadra

/// Synthetic data only. Dates are plain "yyyy-MM-dd" strings, as in the app.
@Suite struct UnusualSpendingTests {
    private let now = Fmt.day.date(from: "2027-03-15")!
    private let same: (Int, String) -> Int? = { cents, _ in cents }

    private func day(_ offset: Int, from base: String = "2027-03-15") -> String {
        Fmt.day.string(from: Calendar.current.date(byAdding: .day, value: offset, to: Fmt.day.date(from: base)!)!)
    }
    private func tx(_ merchant: String, _ date: String, _ cents: Int, category: String = "Compras", currency: String = "DOP", splits: [Split]? = nil, id: String? = nil) -> Tx {
        Tx(id: id ?? UUID().uuidString, merchant: merchant, category: category, accountName: "Efectivo", amountCents: -cents, currency: currency, occurredOn: date, reviewed: false, tags: nil, splits: splits)
    }
    /// `count` earlier charges at one merchant, every 10 days before 2027-03-01.
    private func history(_ merchant: String, count: Int = 4, cents: Int = 10_000, category: String = "Compras") -> [Tx] {
        (0..<count).map { tx(merchant, day(-20 - $0 * 10), cents, category: category) }
    }
    private func detect(_ list: [Tx], recurring: [String] = [], state: UnusualState = UnusualState(), now: Date? = nil, toBase: ((Int, String) -> Int?)? = nil) -> [UnusualSpending.Finding] {
        UnusualSpending.detect(transactions: list, recurringNames: recurring, state: state, now: now ?? self.now, toBase: toBase ?? same)
    }

    // MARK: Merchant spike

    @Test func spikeIsFlaggedAtTheThresholdAndNotBelow() {
        let base = history("Ferretería Sol")
        // median 10000, MAD 0: line is 2.5 x = 25000.
        #expect(detect(base + [tx("Ferretería Sol", day(0), 24_999)]).filter { $0.kind == .merchantSpike }.isEmpty)
        let hit = detect(base + [tx("Ferretería Sol", day(0), 25_000)]).filter { $0.kind == .merchantSpike }
        #expect(hit.count == 1)
        #expect(hit.first?.reason.typicalCents == 10_000 && hit.first?.reason.amountCents == 25_000 && hit.first?.reason.priorCount == 4)
    }

    @Test func fewerThanFourEarlierChargesGiveNothing() {
        #expect(detect(history("Ferretería Sol", count: 3) + [tx("Ferretería Sol", day(0), 90_000)]).isEmpty)
        #expect(detect(history("Ferretería Sol", count: 4) + [tx("Ferretería Sol", day(0), 90_000)]).count == 1)
    }

    @Test func chargesOlderThanTwelveMonthsAreNotHistory() {
        let old = (0..<4).map { tx("Ferretería Sol", day(-400 - $0), 10_000) }
        #expect(detect(old + [tx("Ferretería Sol", day(0), 90_000)]).isEmpty)
    }

    @Test func aWideSpreadRaisesTheLine() {
        // Earlier charges 2000, 4000, 10000, 16000, 18000: median 10000, MAD 6000, line 10000 + 3 x 8895.6 = 36687.
        let spread = [2_000, 4_000, 10_000, 16_000, 18_000].enumerated().map { tx("Cafetería", day(-20 - $0.offset * 10), $0.element) }
        #expect(detect(spread + [tx("Cafetería", day(0), 30_000)]).isEmpty)
        #expect(detect(spread + [tx("Cafetería", day(0), 40_000)]).count == 1)
    }

    @Test func sensitivityChangesTheResult() {
        let list = history("Ferretería Sol") + [tx("Ferretería Sol", day(0), 30_000)]
        #expect(detect(list).count == 1)
        var fewer = UnusualState(); fewer.sensitivity = .fewer
        #expect(detect(list, state: fewer).isEmpty)
    }

    @Test func aSmallExcessIsNotFlagged() {
        // 4 x 100 then 260: ratio passes but the excess (160) is under the 500 floor.
        #expect(detect(history("Kiosco", cents: 100) + [tx("Kiosco", day(0), 260)]).isEmpty)
    }

    // MARK: Category spike

    @Test func categorySpikeNeedsEightEarlierOnes() {
        func shops(_ n: Int) -> [Tx] { (0..<n).map { tx("Tienda \($0)", day(-20 - $0), 2_000, category: "Alimentación") } }
        let big = tx("Tienda nueva", day(0), 9_000, category: "Alimentación")
        #expect(detect(shops(7) + [big]).isEmpty)
        let found = detect(shops(8) + [big])
        #expect(found.count == 1 && found.first?.kind == .categorySpike && found.first?.category == "Alimentación")
    }

    @Test func aMerchantSpikeDoesNotAlsoRaiseACategorySpike() {
        let list = (0..<4).map { tx("Súper", day(-20 - $0 * 10), 2_000, category: "Alimentación") } + (0..<6).map { tx("Otra \($0)", day(-25 - $0), 2_000, category: "Alimentación") } + [tx("Súper", day(0), 9_000, category: "Alimentación")]
        #expect(detect(list).map(\.kind) == [.merchantSpike])
    }

    @Test func splitsAreCheckedPerPart() {
        let past = (0..<8).map { tx("Tienda \($0)", day(-20 - $0), 2_000, category: "Alimentación") }
        let parts = [Split(category: "Alimentación", amount: 80), Split(category: "Hogar", amount: 20)]
        let found = detect(past + [tx("Mercado", day(0), 10_000, category: "Hogar", splits: parts)])
        #expect(found.count == 1 && found.first?.category == "Alimentación" && found.first?.reason.amountCents == 8_000)
    }

    // MARK: Duplicates

    @Test func sameChargeOneDayApartIsADuplicateAndTwoDaysIsNot() {
        let one = detect([tx("Uber", day(-1), 5_000, id: "a"), tx("Uber", day(0), 5_000, id: "b")])
        #expect(one.count == 1 && one.first?.kind == .duplicate && one.first?.txIds == ["a", "b"] && one.first?.reason.gapDays == 1)
        #expect(detect([tx("Uber", day(-2), 5_000), tx("Uber", day(0), 5_000)]).isEmpty)
        #expect(detect([tx("Uber", day(0), 5_000), tx("Uber", day(0), 5_000)]).count == 1)
    }

    @Test func duplicateNeedsSameMerchantAmountCurrencyAndExpenses() {
        #expect(detect([tx("Uber", day(-1), 5_000), tx("Lyft", day(0), 5_000)]).isEmpty)
        #expect(detect([tx("Uber", day(-1), 5_000), tx("Uber", day(0), 5_001)]).isEmpty)
        #expect(detect([tx("Uber", day(-1), 5_000, currency: "USD"), tx("Uber", day(0), 5_000)], toBase: { c, _ in c }).isEmpty)
        var income = tx("Uber", day(0), 5_000); income.amountCents = 5_000
        #expect(detect([tx("Uber", day(-1), 5_000), income]).isEmpty)
    }

    @Test func transfersAndKnownRecurringItemsAreNotDuplicates() {
        #expect(detect([tx("Banco", day(-1), 5_000, category: "Transferencia"), tx("Banco", day(0), 5_000, category: "Transferencia")]).isEmpty)
        #expect(detect([tx("Gimnasio", day(-1), 5_000), tx("Gimnasio", day(0), 5_000)], recurring: ["gimnasio "]).isEmpty)
    }

    @Test func aMerchantThatRepeatsEveryFewDaysIsNotFlagged() {
        // Daily bus fare: three or more close pairs in the year.
        let fares = (0..<8).map { tx("Metro", day(-$0), 500) }
        #expect(detect(fares).isEmpty)
    }

    // MARK: Price increase

    private func monthly(_ last: Int) -> [Tx] {
        [tx("Netflix", "2026-12-15", 1_000), tx("Netflix", "2027-01-14", 1_000), tx("Netflix", "2027-02-13", 1_000), tx("Netflix", "2027-03-15", last)]
    }

    @Test func priceIncreaseAgreesWithTheSubscriptionDetector() throws {
        let list = monthly(1_500)
        let sub = try #require(SubscriptionDetector.detect(list, now: now, convert: { a, _ in a }).first)
        #expect(sub.priceWentUp)
        let found = try #require(detect(list).first)
        #expect(found.kind == .priceIncrease && found.reason.amountCents == 1_500 && found.reason.typicalCents == 1_000)
        #expect(detect(monthly(1_000)).isEmpty)
    }

    @Test func aTinyRiseIsLeftAlone() {
        #expect(SubscriptionDetector.detect(monthly(1_010), now: now, convert: { a, _ in a }).first?.priceWentUp == true)
        #expect(detect(monthly(1_010)).isEmpty)
    }

    // MARK: First large merchant

    @Test func firstLargeMerchantIsOffByDefault() {
        let history = (0..<40).map { tx("Tienda \($0 % 5)", day(-100 + $0), 2_000) }
        let list = history + [tx("Joyería", day(0), 90_000)]
        #expect(detect(list).isEmpty)
        var on = UnusualState(); on.setEnabled(true, .firstLarge)
        let found = detect(list, state: on)
        #expect(found.count == 1 && found.first?.kind == .firstLarge && found.first?.severity == .low)
    }

    // MARK: Suppression, ids, money

    @Test func dismissedAndSilencedFindingsStayOut() throws {
        let list = history("Ferretería Sol") + [tx("Ferretería Sol", day(0), 60_000)]
        let found = try #require(detect(list).first)
        var state = UnusualState(); state.dismiss(found.id)
        #expect(detect(list, state: state).isEmpty)
        var silenced = UnusualState(); silenced.silence(.merchantSpike, merchant: "  FERRETERÍA sol ")
        #expect(detect(list, state: silenced).isEmpty)
        // Silencing one kind leaves the others.
        var other = UnusualState(); other.silence(.duplicate, merchant: "Ferretería Sol")
        #expect(detect(list, state: other).count == 1)
    }

    @Test func disabledKindsAreNotComputed() {
        var state = UnusualState(); state.setEnabled(false, .duplicate)
        #expect(detect([tx("Uber", day(-1), 5_000), tx("Uber", day(0), 5_000)], state: state).isEmpty)
    }

    @Test func idsAreStableAcrossRunsAndOrder() {
        let list = history("Ferretería Sol") + [tx("Ferretería Sol", day(0), 60_000)] + [tx("Uber", day(-1), 5_000, id: "x"), tx("Uber", day(0), 5_000, id: "y")]
        let a = detect(list), b = detect(list.reversed())
        #expect(a.map(\.id) == b.map(\.id) && a.count == 2)
        #expect(Set(a.map(\.id)).count == 2 && a.allSatisfy { $0.id.hasPrefix("u") && $0.id.count == 17 })
        #expect(UnusualSpending.stableID(.duplicate, ["x", "y"]) == UnusualSpending.stableID(.duplicate, ["x", "y"]))
        #expect(UnusualSpending.stableID(.duplicate, ["x", "y"]) != UnusualSpending.stableID(.merchantSpike, ["x", "y"]))
    }

    @Test func foreignCurrencyIsConvertedAndMissingRatesAreSkipped() {
        let rate: (Int, String) -> Int? = { cents, currency in currency == "DOP" ? cents : currency == "USD" ? cents * 60 : nil }
        // Earlier charges in USD (100 each = 6000 DOP), the new one in DOP at 15000.
        let usd = (0..<4).map { tx("Amazon", day(-20 - $0 * 10), 100, currency: "USD") }
        let found = detect(usd + [tx("Amazon", day(0), 15_000)], toBase: rate)
        #expect(found.count == 1 && found.first?.reason.typicalCents == 6_000)
        let unknown = (0..<4).map { tx("Amazon", day(-20 - $0 * 10), 100, currency: "XXX") }
        #expect(detect(unknown + [tx("Amazon", day(0), 15_000)], toBase: rate).isEmpty)
        #expect(detect([tx("Uber", day(-1), 5_000, currency: "XXX"), tx("Uber", day(0), 5_000, currency: "XXX")], toBase: rate).isEmpty)
    }

    @Test func leapDayLooksBackToFebruaryTwentyEighth() {
        let leap = Fmt.day.date(from: "2028-02-29")!
        func run(_ date: String) -> Int {
            detect((0..<4).map { tx("Ferretería Sol", date, 10_000, id: "p\($0)") } + [tx("Ferretería Sol", "2028-02-29", 60_000)], now: leap).count
        }
        #expect(run("2027-02-28") == 1)
        #expect(run("2027-02-27") == 0)
    }

    @Test func recentKeepsTheLastFourteenDays() {
        let list = history("Ferretería Sol") + [tx("Ferretería Sol", day(-20), 90_000), tx("Ferretería Sol", day(0), 90_000)]
        let all = detect(list)
        #expect(all.count == 2)
        #expect(UnusualSpending.recent(all, now: now).map(\.date) == [day(0)])
        #expect(UnusualSpending.recent(all, now: now, days: 14).count == 1)
    }

    @Test func tenThousandTransactionsRunUnderASecond() {
        var list: [Tx] = []
        for i in 0..<10_000 { list.append(tx("Comercio \(i % 300)", day(-(i % 360)), 1_000 + (i * 37) % 9_000, category: ["Alimentación", "Compras", "Hogar", "Salud"][i % 4])) }
        let start = ContinuousClock.now
        _ = detect(list)
        #expect(ContinuousClock.now - start < .seconds(1))
    }
}
