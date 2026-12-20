import Foundation
import Testing
@testable import Cuadra

struct WeekReviewTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day))! }
    private func tx(_ date: String, _ cents: Int, _ cat: String = "Comida", reviewed: Bool = true) -> Tx {
        Tx(id: nil, merchant: "m", category: cat, accountName: "a", amountCents: cents, currency: "DOP", occurredOn: date, reviewed: reviewed, tags: nil)
    }
    private func make(_ txs: [Tx], budgets: [WeekReview.BudgetLine] = []) -> WeekReview.Review {
        WeekReview.make(txs, budgets: budgets, today: d(2026, 12, 20), calendar: cal) { amount, _ in amount }
    }

    @Test func weekWindowsAreSevenDaysEach() {
        // Today is 12-20: this week is 12-14...12-20, last week is 12-07...12-13.
        let r = make([tx("2026-12-14", -1_000), tx("2026-12-20", -2_000), tx("2026-12-13", -500), tx("2026-12-07", -700), tx("2026-12-06", -9_999), tx("2026-12-21", -9_999)])
        #expect(r.spentCents == 3_000)
        #expect(r.previousCents == 1_200)
    }
    @Test func incomeIsNotSpending() {
        #expect(make([tx("2026-12-20", 50_000), tx("2026-12-20", -100)]).spentCents == 100)
    }
    @Test func topThreeCategoriesLargestFirst() {
        let r = make([tx("2026-12-18", -100, "A"), tx("2026-12-18", -400, "B"), tx("2026-12-18", -300, "C"), tx("2026-12-18", -200, "D"), tx("2026-12-18", -150, "B")])
        #expect(r.topCategories == [.init(name: "B", cents: 550), .init(name: "C", cents: 300), .init(name: "D", cents: 200)])
    }
    @Test func budgetsAtEightyPercentOrMoreSortedByUse() {
        let lines = [WeekReview.BudgetLine(category: "A", spentCents: 79, plannedCents: 100), .init(category: "B", spentCents: 80, plannedCents: 100), .init(category: "C", spentCents: 150, plannedCents: 100), .init(category: "D", spentCents: 5, plannedCents: 0)]
        #expect(make([], budgets: lines).nearLimit.map(\.category) == ["C", "B"])
    }
    @Test func countsUnreviewedAndEmptyState() {
        #expect(make([tx("2026-01-01", -1, reviewed: false), tx("2026-01-01", -1)]).toReview == 1)
        #expect(make([]).isEmpty)
    }
    @Test func remindersFireOnSundayAt19() {
        // 2026-12-20 is a Sunday.
        let dates = WeekReviewReminder.fireDates(after: d(2026, 12, 20).addingTimeInterval(20 * 3600), weeks: 3, calendar: cal)
        #expect(dates.count == 3)
        #expect(dates.allSatisfy { cal.component(.weekday, from: $0) == 1 && cal.component(.hour, from: $0) == 19 })
        #expect(cal.dateComponents([.month, .day], from: dates[0]).day == 27)
        #expect(WeekReviewReminder.fireDates(after: d(2026, 12, 20).addingTimeInterval(10 * 3600), weeks: 1, calendar: cal).first == d(2026, 12, 20).addingTimeInterval(19 * 3600))
    }
}
