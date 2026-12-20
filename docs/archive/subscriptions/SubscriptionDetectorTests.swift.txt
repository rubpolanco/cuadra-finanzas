import Foundation
import Testing
@testable import Cuadra

/// Synthetic data only.
@Suite struct SubscriptionDetectorTests {
    private let id: Aggregates.Convert = { amount, _ in amount }
    private let now = Fmt.day.date(from: "2026-12-19")!

    private func tx(_ merchant: String, _ date: String, _ amount: Int = 1_000) -> Tx {
        Tx(id: UUID().uuidString, merchant: merchant, category: "Ocio", accountName: "Efectivo", amountCents: -amount * 100, currency: "DOP", occurredOn: date, reviewed: false, tags: nil)
    }
    private func detect(_ list: [Tx]) -> [SubscriptionDetector.Subscription] { SubscriptionDetector.detect(list, now: now, convert: id) }

    @Test func monthlyChargesAreFound() throws {
        let found = try #require(detect([tx("Netflix", "2026-10-05"), tx("Netflix", "2026-11-05"), tx("Netflix", "2026-12-05")]).first)
        #expect(found.period == .monthly)
        #expect(found.monthlyCost == 1_000)
        #expect(Fmt.day.string(from: found.nextDate) == "2027-01-04")
    }

    @Test func twoChargesAreNotEnoughForAMonthlyPlan() {
        #expect(detect([tx("Netflix", "2026-11-05"), tx("Netflix", "2026-12-05")]).isEmpty)
    }

    @Test func irregularGapsAreNotASubscription() {
        #expect(detect([tx("Colmado", "2026-10-02"), tx("Colmado", "2026-10-09"), tx("Colmado", "2026-11-20"), tx("Colmado", "2026-12-18")]).isEmpty)
    }

    @Test func aPriceIncreaseIsFlagged() throws {
        let found = try #require(detect([tx("Spotify", "2026-10-10", 500), tx("Spotify", "2026-11-10", 500), tx("Spotify", "2026-12-10", 600)]).first)
        #expect(found.priceWentUp)
        #expect(found.previousAmount == 500)
    }

    @Test func aCancelledOneIsDropped() {
        #expect(detect([tx("Gym", "2026-06-01"), tx("Gym", "2026-07-01"), tx("Gym", "2026-08-01")]).isEmpty)
    }

    @Test func yearlyNeedsTwoCharges() throws {
        let found = try #require(detect([tx("Seguro", "2025-12-15", 12_000), tx("Seguro", "2026-12-15", 12_000)]).first)
        #expect(found.period == .yearly)
        #expect(found.monthlyCost == 1_000)
    }

    @Test func variableAmountsAreNotASubscription() {
        #expect(detect([tx("Super", "2026-10-05", 500), tx("Super", "2026-11-05", 4_000), tx("Super", "2026-12-05", 900)]).isEmpty)
    }

    @Test func incomeIsIgnored() {
        var salary = tx("Empresa", "2026-10-01"); salary.amountCents = 5_000_000
        var two = salary; two.occurredOn = "2026-11-01"; var three = salary; three.occurredOn = "2026-12-01"
        #expect(detect([salary, two, three]).isEmpty)
    }

    @Test func aBillThatSwingsByHalfIsNotASubscription() {
        #expect(detect([tx("Edesur", "2026-10-05", 1_000), tx("Edesur", "2026-11-05", 1_500), tx("Edesur", "2026-12-05", 1_000)]).isEmpty)
    }

    @Test func aMerchantVisitedTwiceNearTheSameDateIsNotMonthly() {
        #expect(detect([tx("Cafe", "2026-12-01"), tx("Cafe", "2026-12-18")]).isEmpty)
    }

    @Test func aYearlyChargeWithAWildPriceChangeIsIgnored() {
        #expect(detect([tx("Dentista", "2025-12-15", 2_000), tx("Dentista", "2026-12-15", 9_000)]).isEmpty)
    }

    @Test func sameDayChargesCountOnce() {
        #expect(detect([tx("Netflix", "2026-12-05"), tx("Netflix", "2026-12-05"), tx("Netflix", "2026-11-05")]).isEmpty)
    }
}
