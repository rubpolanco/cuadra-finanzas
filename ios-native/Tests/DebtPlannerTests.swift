import Foundation
import Testing
@testable import Cuadra

struct DebtPlannerTests {
    private func debt(_ id: String, _ balance: Int, _ apr: Double, _ minimum: Int, name: String? = nil) -> DebtPlanner.DebtInput {
        DebtPlanner.DebtInput(id: id, name: name ?? id, balanceCents: balance, apr: apr, minimumCents: minimum)
    }
    private func step(_ plan: DebtPlanner.Plan, _ month: Int, _ id: String) -> DebtPlanner.Step? {
        plan.steps.first { $0.month == month && $0.debtId == id }
    }
    private let a = DebtPlanner.DebtInput(id: "A", name: "A", balanceCents: 100_000, apr: 10, minimumCents: 5_000)
    private let b = DebtPlanner.DebtInput(id: "B", name: "B", balanceCents: 300_000, apr: 24, minimumCents: 10_000)

    @Test func interestRoundsHalfUp() {
        #expect(DebtPlanner.monthlyInterest(10_050, apr: 6) == 50)
        #expect(DebtPlanner.monthlyInterest(10_100, apr: 6) == 51)
        #expect(DebtPlanner.monthlyInterest(10_150, apr: 6) == 51)
        #expect(DebtPlanner.monthlyInterest(10_100, apr: 0) == 0)
    }

    @Test func singleDebtAgreesWithOldPayoff() {
        for (cents, apr, minimum) in [(1_000_000, 18.0, 50_000), (250_000, 24.99, 15_000), (5_000_000, 7.5, 120_000)] {
            let new = DebtPlanner.plan([debt("X", cents, apr, minimum)], strategy: .avalanche, rollover: false)
            let old = payoff(balance: Double(cents) / 100, apr: apr, monthly: Double(minimum) / 100)
            #expect(old != nil && !new.neverPaysOff)
            guard let old else { continue }
            #expect(abs(new.months - old.months) <= 1)
            #expect(abs(Double(new.totalInterestCents) / 100 - old.interest) <= 0.01 * Double(new.months) + 0.05)
        }
    }

    @Test func singleDebtRolloverMatchesBaseline() {
        let d = debt("X", 500_000, 20, 20_000)
        #expect(DebtPlanner.plan([d], strategy: .snowball) == DebtPlanner.plan([d], strategy: .snowball, rollover: false))
    }

    @Test func totalPaidIsPrincipalPlusInterest() {
        let debts = [a, b, debt("C", 75_321, 17.3, 3_000)]
        for strategy in DebtPlanner.Strategy.allCases {
            let p = DebtPlanner.plan(debts, extraCents: 7_777, strategy: strategy)
            #expect(!p.neverPaysOff)
            #expect(p.totalPaidCents == p.startBalanceCents + p.totalInterestCents)
            #expect(p.balanceByMonth.last == 0)
            #expect(p.balanceByMonth.count == p.months + 1)
            #expect(p.payoffOrder.count == 3)
        }
    }

    @Test func snowballAndAvalancheDifferInOrderAndCost() {
        let snow = DebtPlanner.plan([a, b], extraCents: 10_000, strategy: .snowball)
        let aval = DebtPlanner.plan([a, b], extraCents: 10_000, strategy: .avalanche)
        #expect(snow.payoffOrder.first == "A")
        #expect(aval.payoffOrder.first == "B")
        #expect(aval.totalInterestCents < snow.totalInterestCents)
        #expect(aval.months <= snow.months)
    }

    @Test func listedFollowsGivenOrder() {
        #expect(DebtPlanner.targetOrder([b, a], strategy: .listed) == [0, 1])
        let p = DebtPlanner.plan([b, a], extraCents: 50_000, strategy: .listed)
        #expect(p.payoffOrder.first == "B")
    }

    @Test func freedMinimumRollsToNextDebt() {
        let p = DebtPlanner.plan([a, b], extraCents: 10_000, strategy: .snowball)
        let clearMonth = p.payoffMonth["A"]!
        let last = step(p, clearMonth, "A")!
        #expect(last.balanceCents == 0)
        #expect(last.paymentCents <= 15_000)
        // The last payment is partial: what A does not use goes to B the same month.
        #expect(last.paymentCents + step(p, clearMonth, "B")!.paymentCents == 25_000)
        #expect(step(p, clearMonth + 1, "B")!.paymentCents == 25_000)
    }

    @Test func extraPaymentSavesInterestAndMonths() {
        let d = debt("X", 500_000, 20, 20_000)
        let none = DebtPlanner.outcome([d], extraCents: 0, strategy: .avalanche)
        let more = DebtPlanner.outcome([d], extraCents: 10_000, strategy: .avalanche)
        #expect(none.interestSavedCents == 0)
        #expect((more.interestSavedCents ?? 0) > 0)
        #expect((more.monthsSaved ?? 0) > 0)
        #expect(more.plan.months < none.plan.months)
    }

    @Test func zeroRateDebtHasNoInterest() {
        let p = DebtPlanner.plan([debt("Z", 100_000, 0, 25_000)], strategy: .snowball)
        #expect(p.months == 4)
        #expect(p.totalInterestCents == 0)
        #expect(p.totalPaidCents == 100_000)
        #expect(p.payoffMonth["Z"] == 4)
    }

    @Test func debtWithoutMinimumIsPaidFromFreedMoney() {
        let free = debt("A", 50_000, 0, 0), small = debt("B", 20_000, 0, 10_000)
        let out = DebtPlanner.outcome([free, small], extraCents: 0, strategy: .snowball)
        #expect(out.plan.payoffMonth["B"] == 2)
        #expect(out.plan.payoffMonth["A"] == 7)
        #expect(out.baseline.neverPaysOff)
        #expect(out.interestSavedCents == nil)
    }

    @Test func paymentThatMatchesInterestNeverPaysOff() {
        // 24 percent on 10,000.00 is 200.00 a month.
        let p = DebtPlanner.plan([debt("X", 1_000_000, 24, 20_000)], strategy: .avalanche)
        #expect(p.neverPaysOff)
        #expect(p.months == DebtPlanner.maxMonths)
        #expect(p.remainingIds == ["X"])
        #expect(p.firstMonthInterestCents == 20_000)
        #expect(p.monthlyPoolCents == 20_000)
        #expect(p.steps.allSatisfy { $0.month <= 12 })
        #expect(DebtPlanner.plan([debt("X", 1_000_000, 24, 19_999)], strategy: .avalanche).neverPaysOff)
    }

    @Test func hundredYearCapStopsTheLoop() {
        let p = DebtPlanner.plan([debt("X", 100_000, 12, 1_000)], strategy: .snowball)
        #expect(p.neverPaysOff)
        #expect(p.balanceByMonth.count == DebtPlanner.maxMonths + 1)
    }

    @Test func hugeBalancesAreClamped() {
        let one = DebtPlanner.plan([debt("H", Int.max, 0, 1_000_000_000_000_000)], strategy: .snowball)
        #expect(one.months == 1 && !one.neverPaysOff)
        let grows = DebtPlanner.plan([debt("H", Int.max, 30, 0)], strategy: .snowball)
        #expect(grows.neverPaysOff)
        #expect(grows.balanceByMonth.allSatisfy { $0 >= 0 })
    }

    @Test func emptyAndPaidDebtsGiveAnEmptyPlan() {
        let p = DebtPlanner.plan([debt("X", 0, 10, 100)], strategy: .snowball)
        #expect(p.months == 0 && p.steps.isEmpty && !p.neverPaysOff)
        #expect(DebtPlanner.plan([], strategy: .avalanche).balanceByMonth == [0])
    }

    @Test func tiesBreakByNameThenId() {
        let x = debt("2", 100, 10, 1, name: "Beta"), y = debt("1", 100, 10, 1, name: "Alfa"), z = debt("0", 100, 10, 1, name: "Alfa")
        #expect(DebtPlanner.targetOrder([x, y, z], strategy: .snowball) == [2, 1, 0])
        #expect(DebtPlanner.targetOrder([x, y, z], strategy: .avalanche) == [2, 1, 0])
        #expect(DebtPlanner.targetOrder([debt("p", 500, 5, 1), debt("q", 100, 20, 1), debt("r", 300, 20, 1)], strategy: .avalanche) == [1, 2, 0])
    }

    @Test func foreignCurrencyIsConvertedOnceAndMissingRatesAreListed() {
        let rates = ["DOP": 1.0, "USD": 60.5]
        let convert: (Double, String) -> Double = { $0 * (rates[$1] ?? 1) }
        let debts = [
            Debt(id: "d1", name: "Tarjeta", debtType: "credit_card", currency: "USD", originalCents: 10_000, currentCents: 10_000, apr: 20, minimumCents: 500, dueDay: nil, closingDay: nil),
            Debt(id: "d2", name: "Local", debtType: "loan", currency: "DOP", originalCents: 80_000, currentCents: 80_000, apr: 12, minimumCents: 4_000, dueDay: nil, closingDay: nil),
            Debt(id: "d3", name: "Euro", debtType: "loan", currency: "EUR", originalCents: 9_000, currentCents: 9_000, apr: 5, minimumCents: 300, dueDay: nil, closingDay: nil),
            Debt(id: "d4", name: "Pagada", debtType: "loan", currency: "DOP", originalCents: 9_000, currentCents: 0, apr: 5, minimumCents: 300, dueDay: nil, closingDay: nil),
        ]
        let result = DebtPlanner.inputs(from: debts, base: "DOP", rates: rates, convert: convert)
        #expect(result.skipped == ["EUR"])
        #expect(result.inputs.map(\.id) == ["d1", "d2"])
        #expect(result.inputs[0].balanceCents == 605_000)
        #expect(result.inputs[0].minimumCents == 30_250)
        #expect(result.inputs[1].balanceCents == 80_000)
    }

    @Test func payoffDateAddsMonths() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let jan31 = cal.date(from: DateComponents(year: 2026, month: 1, day: 31))!
        let got = DebtPlanner.payoffDate(months: 13, from: jan31, calendar: cal)!
        let c = cal.dateComponents([.year, .month], from: got)
        #expect(c.year == 2027 && c.month == 2)
    }
}
