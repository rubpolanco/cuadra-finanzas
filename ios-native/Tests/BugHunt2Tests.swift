import Testing
import Foundation
@testable import Cuadra

@Suite(.serialized) @MainActor
struct BugHunt2Tests {
    @Test func typedAmountReadsDecimalMarksAndRejectsJunk() {
        #expect(typedAmount("1,5") == 1.5)
        #expect(typedAmount(" 12.50 ") == 12.5)
        #expect(typedAmount("-3") == -3)
        #expect(typedAmount("0") == 0)
        #expect(typedAmount("") == nil)
        #expect(typedAmount("abc") == nil)
        #expect(typedAmount("inf") == nil)
        #expect(typedAmount("nan") == nil)
    }

    @Test func budgetLineWithACommaIsNotSavedAsZero() {
        #expect(BudgetMath.plannedCents("1500,50") == 150_050)
        #expect(BudgetMath.plannedCents("1500.5") == 150_050)
        #expect(BudgetMath.plannedCents("-20") == 0)
        #expect(BudgetMath.plannedCents("") == 0)
        #expect(BudgetMath.plannedCents("1e20") == 1_000_000_000_000_000)
        #expect(BudgetMath.plannedCents("1e999") == 0) // not finite: refused, not clamped
    }

    @Test func dayOfMonthOnlyAcceptsOneToThirtyOne() {
        #expect(dayOfMonth("15") == 15)
        #expect(dayOfMonth(" 31 ") == 31)
        #expect(dayOfMonth("0") == nil)
        #expect(dayOfMonth("32") == nil)
        #expect(dayOfMonth("-5") == nil)
        #expect(dayOfMonth("") == nil)
        #expect(dayOfMonth("x") == nil)
    }

    @Test func secondTapWhileASaveRunsIsIgnored() async {
        let gate = SaveGate()
        var runs = 0
        var release = false
        gate.run { runs += 1; while !release { try? await Task.sleep(nanoseconds: 5_000_000) } }
        gate.run { runs += 1 }
        #expect(gate.busy)
        release = true
        for _ in 0..<500 where gate.busy { try? await Task.sleep(nanoseconds: 10_000_000) }
        #expect(runs == 1)
        gate.run { runs += 1 }
        for _ in 0..<500 where gate.busy { try? await Task.sleep(nanoseconds: 10_000_000) }
        #expect(runs == 2)
    }

    @Test func aCurrencyOnlyUsedByALoanCountsAsInUse() {
        let store = Store()
        store.loans = [Loan(id: "l1", counterparty: "Ana", direction: "lent", amountCents: 1000, currency: "ZZZ", date: "2026-01-01", dueOn: nil, note: nil, status: "open")]
        #expect(store.currenciesMissingRate.contains("ZZZ"))
    }

    @Test func settlementsOfAnotherGroupDoNotCountHere() {
        let store = Store()
        store.activeHouseholdId = "h2"
        store.settlements = [
            Settlement(id: "a", householdId: "h1", from: "u1", to: "u2", amountCents: 500, date: "2026-01-01"),
            Settlement(id: "b", householdId: "h2", from: "u1", to: "u2", amountCents: 700, date: "2026-01-02"),
        ]
        #expect(store.activeSettlements.map(\.id) == ["b"])
    }
}
