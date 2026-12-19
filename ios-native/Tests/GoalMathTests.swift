import Testing
import Foundation
@testable import Cuadra

/// Synthetic data only.
@Suite struct GoalMathTests {
    private let now = Fmt.day.date(from: "2026-05-20")!
    private func goal(target: Int, current: Int, deadline: String?) -> Goal {
        Goal(id: "g", name: "Viaje", targetCents: target, currentCents: current, currency: "DOP", deadline: deadline)
    }

    @Test func splitsWhatIsLeftOverTheMonthsAhead() {
        #expect(goal(target: 1_200_000, current: 0, deadline: "2026-11-20").monthlyNeeded(now: now) == 2_000)
    }

    @Test func lessThanAMonthAwayCountsAsOneMonth() {
        #expect(goal(target: 100_000, current: 40_000, deadline: "2026-06-01").monthlyNeeded(now: now) == 600)
    }

    @Test func noDeadlineMeansNoSuggestion() {
        #expect(goal(target: 100_000, current: 0, deadline: nil).monthlyNeeded(now: now) == nil)
        #expect(goal(target: 100_000, current: 0, deadline: "not a date").monthlyNeeded(now: now) == nil)
    }

    @Test func pastDeadlineAndMetGoalsGiveNothing() {
        #expect(goal(target: 100_000, current: 0, deadline: "2026-01-01").monthlyNeeded(now: now) == nil)
        #expect(goal(target: 100_000, current: 100_000, deadline: "2026-11-20").monthlyNeeded(now: now) == nil)
    }
}
