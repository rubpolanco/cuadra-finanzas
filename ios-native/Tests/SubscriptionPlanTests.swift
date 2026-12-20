import Foundation
import Testing
@testable import Cuadra

/// Synthetic data only. A fixed UTC calendar keeps daylight saving out of the dates.
@Suite struct SubscriptionPlanTests {
    private let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private func day(_ s: String) -> Date {
        let p = s.split(separator: "-").map { Int($0)! }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))!
    }
    private func text(_ d: Date?) -> String { d.map { SubscriptionPlan.dayString($0, calendar: cal) } ?? "nil" }
    private func tx(_ date: String, _ cents: Int, _ currency: String = "DOP", _ merchant: String = "Netflix") -> Tx {
        Tx(id: UUID().uuidString, merchant: merchant, category: "Ocio", accountName: "Efectivo", amountCents: cents, currency: currency, occurredOn: date, reviewed: false, tags: nil)
    }
    private func change(_ list: [Tx]) -> SubscriptionPlan.PriceChange? { SubscriptionPlan.priceChange(merchant: "Netflix", cadence: .monthly, transactions: list) }
    private func sub(_ merchant: String = "Netflix", amount: Double = 10, period: SubscriptionDetector.Period = .monthly, last: String) -> SubscriptionDetector.Subscription {
        SubscriptionDetector.Subscription(merchant: merchant, amount: amount, period: period, lastDate: day(last), nextDate: day(last), previousAmount: nil)
    }

    // MARK: dates

    @Test func monthlyStepsKeepTheDayAndClampAtMonthEnd() {
        let jan31 = day("2027-01-31")
        #expect(text(SubscriptionPlan.chargeDate(anchor: jan31, step: 1, cadence: .monthly, calendar: cal)) == "2027-02-28")
        #expect(text(SubscriptionPlan.chargeDate(anchor: jan31, step: 2, cadence: .monthly, calendar: cal)) == "2027-03-31")
        #expect(text(SubscriptionPlan.chargeDate(anchor: jan31, step: 3, cadence: .monthly, calendar: cal)) == "2027-04-30")
    }

    @Test func leapYearsAreHandled() {
        #expect(text(SubscriptionPlan.chargeDate(anchor: day("2028-01-31"), step: 1, cadence: .monthly, calendar: cal)) == "2028-02-29")
        #expect(text(SubscriptionPlan.chargeDate(anchor: day("2028-02-29"), step: 1, cadence: .yearly, calendar: cal)) == "2029-02-28")
        #expect(text(SubscriptionPlan.chargeDate(anchor: day("2028-02-29"), step: 4, cadence: .yearly, calendar: cal)) == "2032-02-29")
    }

    @Test func weeklyAndBiweeklyStepByDays() {
        #expect(text(SubscriptionPlan.chargeDate(anchor: day("2026-12-28"), step: 1, cadence: .weekly, calendar: cal)) == "2027-01-04")
        #expect(text(SubscriptionPlan.chargeDate(anchor: day("2026-12-28"), step: 1, cadence: .biweekly, calendar: cal)) == "2027-01-11")
    }

    @Test func daylightSavingDoesNotMoveADay() {
        var ny = Calendar(identifier: .gregorian); ny.timeZone = TimeZone(identifier: "America/New_York")!
        let before = ny.date(from: DateComponents(year: 2027, month: 3, day: 10, hour: 12))!
        let next = SubscriptionPlan.chargeDate(anchor: before, step: 1, cadence: .weekly, calendar: ny)!
        #expect(SubscriptionPlan.dayString(next, calendar: ny) == "2027-03-17")
        #expect(ny.component(.hour, from: next) == 0)
    }

    @Test func nextChargeSkipsPastDates() {
        let next = SubscriptionPlan.nextCharge(anchor: day("2026-10-05"), cadence: .monthly, from: day("2026-12-20"), calendar: cal)
        #expect(text(next) == "2027-01-05")
        #expect(text(SubscriptionPlan.nextCharge(anchor: day("2026-10-05"), cadence: .monthly, from: day("2026-12-05"), calendar: cal)) == "2026-12-05")
    }

    // MARK: totals and shares

    @Test func annualAndMonthlyEquivalent() {
        #expect(SubscriptionPlan.annualCents(1_000, .monthly) == 12_000)
        #expect(SubscriptionPlan.annualCents(1_000, .weekly) == 52_000)
        #expect(SubscriptionPlan.annualCents(1_000, .biweekly) == 26_000)
        #expect(SubscriptionPlan.monthlyCents(12_000, .yearly) == 1_000)
        #expect(SubscriptionPlan.monthlyCents(1_000, .weekly) == 4_333)
        #expect(SubscriptionPlan.monthlyCents(1_000, .monthly) == 1_000)
    }

    @Test func sharesAddUpAndTheUserTakesTheRemainder() {
        #expect(SubscriptionPlan.shareCents(1_000, people: 1) == 1_000)
        #expect(SubscriptionPlan.shareCents(1_000, people: 3) == 334)
        #expect(SubscriptionPlan.shareCents(1_000, people: 4) == 250)
        #expect(SubscriptionPlan.shareCents(1, people: 3) == 1)
        for total in [0, 1, 7, 999, 1_001, 12_345] {
            for people in 1...7 {
                let mine = SubscriptionPlan.shareCents(total, people: people)
                #expect(mine + (people - 1) * (total / people) == total)
            }
        }
    }

    @Test func peopleAreHeldToARange() {
        #expect(SubscriptionPlan.shareCents(900, people: 0) == 900)
        #expect(SubscriptionPlan.shareCents(900, people: -4) == 900)
        #expect(SubscriptionPlan.shareCents(900, people: 1_000) == 900 / 20 + 900 % 20)
    }

    // MARK: upcoming

    @Test func upcomingListsChargesInWindowOrder() {
        let subs = [sub("Netflix", last: "2026-12-05"), sub("Gym", amount: 20, period: .weekly, last: "2026-12-14")]
        let list = SubscriptionPlan.upcoming(subs, prefs: [], from: day("2026-12-20"), days: 30, calendar: cal)
        #expect(list.first.map { text($0.date) } == "2026-12-21")
        #expect(list.filter { $0.merchant == "Gym" }.count == 5)
        #expect(list.filter { $0.merchant == "Netflix" }.map { text($0.date) } == ["2027-01-05"])
        #expect(list == list.sorted { $0.date != $1.date ? $0.date < $1.date : $0.merchant < $1.merchant })
    }

    @Test func theWindowEndsBeforeTheLastDay() {
        let list = SubscriptionPlan.upcoming([sub(last: "2026-12-05")], prefs: [], from: day("2026-12-20"), days: 16, calendar: cal)
        #expect(list.isEmpty)
        #expect(SubscriptionPlan.upcoming([sub(last: "2026-12-05")], prefs: [], from: day("2026-12-20"), days: 17, calendar: cal).count == 1)
    }

    @Test func aPausedSubscriptionIsLeftOut() {
        var pref = SubscriptionPref(key: SubscriptionPlan.key(sub(last: "2026-12-05")))
        pref.paused = true
        #expect(SubscriptionPlan.upcoming([sub(last: "2026-12-05")], prefs: [pref], from: day("2026-12-20"), days: 60, calendar: cal).isEmpty)
        pref.paused = false
        #expect(SubscriptionPlan.upcoming([sub(last: "2026-12-05")], prefs: [pref], from: day("2026-12-20"), days: 60, calendar: cal).count == 2)
    }

    @Test func chargesAfterTheCancelDayAreLeftOut() {
        var pref = SubscriptionPref(key: SubscriptionPlan.key(sub(last: "2026-12-05")))
        pref.cancelOn = "2027-01-31"
        let list = SubscriptionPlan.upcoming([sub(last: "2026-12-05")], prefs: [pref], from: day("2026-12-20"), days: 90, calendar: cal)
        #expect(list.map { text($0.date) } == ["2027-01-05"])
    }

    @Test func weeklyTotalsUseTheUsersShare() {
        let subs = [sub("Netflix", amount: 10, last: "2026-12-05"), sub("Gym", amount: 20, period: .weekly, last: "2026-12-14")]
        var shared = SubscriptionPref(key: SubscriptionPlan.key(subs[1])); shared.people = 2
        let from = day("2026-12-20")
        let charges = SubscriptionPlan.upcoming(subs, prefs: [shared], from: from, days: 30, calendar: cal)
        let weeks = SubscriptionPlan.weeklyTotals(charges, from: from, days: 30, calendar: cal)
        #expect(weeks.count == 5)
        #expect(weeks[0].totalCents == 1_000 && weeks[0].count == 1)
        #expect(weeks[2].totalCents == 1_000 + 1_000)
        #expect(weeks.reduce(0) { $0 + $1.count } == charges.count)
    }

    // MARK: price changes

    @Test func aRealIncomeIsFlaggedWithPercent() throws {
        let c = try #require(change([tx("2026-10-05", -50_000), tx("2026-11-05", -50_000), tx("2026-12-05", -60_000)]))
        #expect(c.oldCents == 50_000 && c.newCents == 60_000 && c.percent == 20 && c.isIncrease)
        #expect(c.currency == "DOP")
    }

    @Test func aDropIsNegative() throws {
        let c = try #require(change([tx("2026-11-05", -60_000), tx("2026-12-05", -45_000)]))
        #expect(c.percent == -25 && !c.isIncrease)
    }

    @Test func percentRoundsHalfAwayFromZero() throws {
        #expect(try #require(change([tx("2026-11-05", -700), tx("2026-12-05", -733)])).percent == 5)
        #expect(try #require(change([tx("2026-11-05", -200), tx("2026-12-05", -205)])).percent == 3)
        #expect(try #require(change([tx("2026-11-05", -200), tx("2026-12-05", -195)])).percent == -3)
    }

    @Test func cleanPricesAreNotAChange() {
        #expect(change([tx("2026-10-05", -50_000), tx("2026-11-05", -50_000), tx("2026-12-05", -50_000)]) == nil)
        #expect(change([tx("2026-11-05", -10_000), tx("2026-12-05", -10_050)]) == nil)
    }

    @Test func aOneOffSpikeIsNotAChange() {
        #expect(change([tx("2026-09-05", -1_000), tx("2026-10-05", -1_000), tx("2026-11-05", -3_000), tx("2026-12-05", -1_000)]) == nil)
    }

    @Test func aNewPriceThatStaysIsAChange() throws {
        let c = try #require(change([tx("2026-09-05", -1_000), tx("2026-10-05", -1_000), tx("2026-11-05", -1_300), tx("2026-12-05", -1_300)]))
        #expect(c.oldCents == 1_000 && c.newCents == 1_300 && c.percent == 30)
        #expect(c.signature.hasPrefix("2026-11-05"))
    }

    @Test func anOldChangeIsNotRaisedAgain() {
        #expect(change([tx("2026-06-05", -1_000), tx("2026-07-05", -1_300), tx("2026-08-05", -1_300), tx("2026-09-05", -1_300), tx("2026-10-05", -1_300)]) == nil)
    }

    @Test func refundsAreIgnored() {
        #expect(change([tx("2026-10-05", -1_000), tx("2026-11-05", -1_000), tx("2026-11-20", 1_000), tx("2026-12-05", -1_000)]) == nil)
    }

    @Test func otherCurrenciesAreIgnored() throws {
        let c = try #require(change([tx("2026-10-05", -1_000), tx("2026-11-05", -1_000), tx("2026-11-20", -9_900, "USD"), tx("2026-12-05", -1_200)]))
        #expect(c.currency == "DOP" && c.oldCents == 1_000 && c.newCents == 1_200)
        let usd = try #require(change([tx("2026-10-05", -1_000, "USD"), tx("2026-11-05", -1_000, "USD"), tx("2026-12-05", -1_200, "USD")]))
        #expect(usd.currency == "USD")
    }

    @Test func aRefundAfterTheLatestChargeDoesNotHideAChange() throws {
        let c = try #require(change([tx("2026-11-05", -1_000), tx("2026-12-05", -1_200), tx("2026-12-09", 1_200)]))
        #expect(c.percent == 20)
    }

    @Test func eachChangeIsAnnouncedOnce() throws {
        let c = try #require(change([tx("2026-11-05", -1_000), tx("2026-12-05", -1_200)]))
        var pref = SubscriptionPref(key: c.key)
        #expect(SubscriptionPlan.unannounced([c], prefs: []).count == 1)
        #expect(SubscriptionPlan.unannounced([c], prefs: [pref]).count == 1)
        pref.notifiedChange = c.signature
        #expect(SubscriptionPlan.unannounced([c], prefs: [pref]).isEmpty)
        let later = try #require(change([tx("2026-11-05", -1_000), tx("2026-12-05", -1_200), tx("2027-01-05", -1_500)]))
        #expect(SubscriptionPlan.unannounced([later], prefs: [pref]).count == 1)
    }

    // MARK: cancelling

    @Test func cancelStateMachine() {
        var pref = SubscriptionPref(key: "k")
        #expect(SubscriptionPlan.cancelState(nil, lastCharge: "2026-12-05", today: "2026-12-20") == .none)
        #expect(SubscriptionPlan.cancelState(pref, lastCharge: "2026-12-05", today: "2026-12-20") == .none)
        pref.cancelOn = "2026-12-31"
        #expect(SubscriptionPlan.cancelState(pref, lastCharge: "2026-12-05", today: "2026-12-20") == .planned("2026-12-31"))
        #expect(SubscriptionPlan.cancelState(pref, lastCharge: "2026-12-05", today: "2026-12-31") == .planned("2026-12-31"))
        #expect(SubscriptionPlan.cancelState(pref, lastCharge: "2026-12-05", today: "2027-01-02") == .done("2026-12-31"))
        #expect(SubscriptionPlan.cancelState(pref, lastCharge: "2026-12-31", today: "2027-01-02") == .done("2026-12-31"))
        #expect(SubscriptionPlan.cancelState(pref, lastCharge: "2027-01-05", today: "2027-01-06") == .stillCharging("2026-12-31"))
    }

    @Test func reminderFiresTheMorningBeforeTheNextCharge() {
        var pref = SubscriptionPref(key: SubscriptionPlan.key(sub(last: "2026-12-05"))); pref.cancelOn = "2027-01-10"
        let fire = SubscriptionPlan.cancelReminder(sub(last: "2026-12-05"), pref: pref, now: day("2026-12-20"), calendar: cal)
        #expect(text(fire) == "2027-01-04")
        #expect(fire.map { cal.component(.hour, from: $0) } == 9)
    }

    @Test func reminderMovesOnWhenTheMorningHasPassed() {
        var pref = SubscriptionPref(key: "k"); pref.cancelOn = "2027-06-01"
        let late = cal.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 10))!
        #expect(text(SubscriptionPlan.cancelReminder(sub(last: "2026-12-05"), pref: pref, now: late, calendar: cal)) == "2027-02-04")
    }

    @Test func noReminderWithoutARequestOrOnceDone() {
        #expect(SubscriptionPlan.cancelReminder(sub(last: "2026-12-05"), pref: nil, now: day("2026-12-20"), calendar: cal) == nil)
        var pref = SubscriptionPref(key: "k"); pref.cancelOn = "2026-12-10"
        #expect(SubscriptionPlan.cancelReminder(sub(last: "2026-12-05"), pref: pref, now: day("2026-12-20"), calendar: cal) == nil)
    }

    @Test func monthEndReminderUsesTheClampedDay() {
        var pref = SubscriptionPref(key: "k"); pref.cancelOn = "2027-06-01"
        #expect(text(SubscriptionPlan.cancelReminder(sub(last: "2027-01-31"), pref: pref, now: day("2027-02-01"), calendar: cal)) == "2027-02-27")
    }

    // MARK: keys

    @Test func keyIgnoresCaseAndSpaces() {
        #expect(SubscriptionPlan.key(merchant: "  Netflix ", cadence: .monthly) == SubscriptionPlan.key(merchant: "NETFLIX", cadence: .monthly))
        #expect(SubscriptionPlan.key(merchant: "Netflix", cadence: .monthly) != SubscriptionPlan.key(merchant: "Netflix", cadence: .yearly))
    }

    @Test func prefsDecodeFromOlderFiles() throws {
        let pref = try JSONDecoder().decode(SubscriptionPref.self, from: Data(#"{"key":"a|monthly"}"#.utf8))
        #expect(pref == SubscriptionPref(key: "a|monthly") && pref.isDefault)
    }
}
