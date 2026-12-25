import Testing
import Foundation
@testable import Cuadra

@Suite struct GoalScenarioTests {
    private let now = Fmt.day.date(from: "2026-05-20")!

    private func goal() -> Goal {
        Goal(id: "scenario", name: "Viaje", targetCents: 1_200_000, currentCents: 0, currency: "DOP", deadline: "2026-11-20")
    }

    @Test func extraContributionShortensTheScenario() {
        let baseline = GoalScenario.project(goal: goal(), monthlyExtraCents: 0, incomeDropCents: 0, debtIncreaseCents: 0, now: now)
        let faster = GoalScenario.project(goal: goal(), monthlyExtraCents: 200_000, incomeDropCents: 0, debtIncreaseCents: 0, now: now)
        #expect(baseline.months == 6)
        #expect(faster.months! < baseline.months!)
    }

    @Test func incomeDropAndDebtIncreaseCanRemoveProjection() {
        let result = GoalScenario.project(goal: goal(), monthlyExtraCents: 0, incomeDropCents: 100_000, debtIncreaseCents: 100_000, now: now)
        #expect(result.months == nil)
        #expect(result.finish == nil)
    }
}
