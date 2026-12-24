import Testing
@testable import Cuadra

@Suite struct BudgetMathTests {
    @Test func unspentPlanCarriesWhenRolloverIsOn() {
        #expect(BudgetMath.carryIn(rollover: true, planned: 10_000, spentLastMonth: 7_500) == 2_500)
    }
    @Test func overspendingCarriesNothing() {
        #expect(BudgetMath.carryIn(rollover: true, planned: 10_000, spentLastMonth: 12_000) == 0)
    }
    @Test func rolloverOffCarriesNothing() {
        #expect(BudgetMath.carryIn(rollover: false, planned: 10_000, spentLastMonth: 1_000) == 0)
    }
    @Test func noPlanCarriesNothing() {
        #expect(BudgetMath.carryIn(rollover: true, planned: 0, spentLastMonth: 0) == 0)
    }

    @Test func averageCentsStaysInWholeCents() {
        #expect(BudgetMath.averageCents([100, 201, 302]) == 201)
        #expect(BudgetMath.averageCents([]) == nil)
    }

    @Test func assignStateFollowsIncomeMinusPlan() {
        #expect(BudgetMath.assignState(income: 1_000, planned: 1_200) == .over)
        #expect(BudgetMath.assignState(income: 1_000, planned: 1_000) == .balanced)
        #expect(BudgetMath.assignState(income: 1_000, planned: 400) == .remaining)
        #expect(BudgetMath.assignState(income: 0, planned: 0) == .balanced)
    }
}
