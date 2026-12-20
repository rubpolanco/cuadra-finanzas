import Foundation
import Testing
@testable import Cuadra

struct SafeToSpendTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day))! }
    private func event(_ day: Int, _ amount: Double, income: Bool = false) -> BillCalendar.Event { BillCalendar.Event(id: "e\(day)", day: day, title: "x", amount: amount, isIncome: income) }

    @Test func breakdownSubtractsEverything() {
        let b = SafeToSpend.Breakdown(incomeCents: 100_000, spentCents: 30_000, billsCents: 20_000, goalsCents: 10_000)
        #expect(b.safeCents == 40_000)
    }
    @Test func canGoNegative() {
        #expect(SafeToSpend.Breakdown(incomeCents: 1_000, spentCents: 5_000, billsCents: 0, goalsCents: 0).safeCents == -4_000)
    }
    @Test func billsCountFromTodayAndSkipIncome() {
        let events = [event(3, 10), event(10, 25.50), event(20, 100), event(25, 999, income: true)]
        #expect(SafeToSpend.upcomingBillsCents(events, today: 10) == 12_550)
        #expect(SafeToSpend.upcomingBillsCents(events, today: 21) == 0)
    }
    @Test func billCentsRoundNotTruncate() {
        #expect(SafeToSpend.upcomingBillsCents([event(5, 19.99)], today: 1) == 1_999)
    }
    @Test func goalSpreadsRemainingOverMonthsToDeadline() {
        // Dec to Mar inclusive is 4 months: 100000 / 4 = 25000.
        #expect(SafeToSpend.goalNeedCents(targetCents: 150_000, currentCents: 50_000, deadline: d(2027, 3, 15), contributedThisMonthCents: 0, now: d(2026, 12, 20), calendar: cal) == 25_000)
        #expect(SafeToSpend.goalNeedCents(targetCents: 150_000, currentCents: 50_000, deadline: d(2027, 3, 15), contributedThisMonthCents: 10_000, now: d(2026, 12, 20), calendar: cal) == 15_000)
        #expect(SafeToSpend.goalNeedCents(targetCents: 150_000, currentCents: 50_000, deadline: d(2027, 3, 15), contributedThisMonthCents: 40_000, now: d(2026, 12, 20), calendar: cal) == 0)
    }
    @Test func goalRoundsUpAndHandlesDeadlineThisMonth() {
        #expect(SafeToSpend.goalNeedCents(targetCents: 100, currentCents: 0, deadline: d(2027, 2, 1), contributedThisMonthCents: 0, now: d(2026, 12, 20), calendar: cal) == 34)
        #expect(SafeToSpend.goalNeedCents(targetCents: 9_000, currentCents: 0, deadline: d(2026, 12, 31), contributedThisMonthCents: 0, now: d(2026, 12, 20), calendar: cal) == 9_000)
    }
    @Test func goalWithoutDeadlinePastDeadlineOrDoneNeedsNothing() {
        #expect(SafeToSpend.goalNeedCents(targetCents: 9_000, currentCents: 0, deadline: nil, contributedThisMonthCents: 0, now: d(2026, 12, 20), calendar: cal) == 0)
        #expect(SafeToSpend.goalNeedCents(targetCents: 9_000, currentCents: 0, deadline: d(2026, 11, 1), contributedThisMonthCents: 0, now: d(2026, 12, 20), calendar: cal) == 0)
        #expect(SafeToSpend.goalNeedCents(targetCents: 9_000, currentCents: 9_000, deadline: d(2027, 6, 1), contributedThisMonthCents: 0, now: d(2026, 12, 20), calendar: cal) == 0)
    }
}
