import Foundation
import Testing
@testable import Cuadra

struct LoanCalculatorTests {
    @Test func annuityMatchesKnownValue() {
        // 10,000.00 at 12 percent over 12 months: 888.49.
        #expect(LoanCalculator.payment(principalCents: 1_000_000, apr: 12, months: 12) == 88_849)
    }

    @Test func fixedTermScheduleClearsTheBalance() {
        let s = LoanCalculator.schedule(principalCents: 1_000_000, apr: 12, months: 12)
        #expect(s.rows.count == 12 && s.months == 12 && !s.neverPaysOff)
        #expect(s.rows.last?.balanceCents == 0)
        #expect(s.totalPaidCents == s.principalCents + s.totalInterestCents)
        #expect(abs(s.totalInterestCents - 66_188) <= 12)
        #expect(abs((s.rows.last?.paymentCents ?? 0) - s.paymentCents) <= 20)
        #expect(s.rows.reduce(0) { $0 + $1.principalCents } == 1_000_000)
    }

    @Test func zeroRateSplitsEvenlyAndLastPaymentAdjusts() {
        #expect(LoanCalculator.payment(principalCents: 100_000, apr: 0, months: 3) == 33_333)
        let s = LoanCalculator.schedule(principalCents: 100_000, apr: 0, months: 3)
        #expect(s.rows.map(\.paymentCents) == [33_333, 33_333, 33_334])
        #expect(s.totalInterestCents == 0)
        let up = LoanCalculator.schedule(principalCents: 200, apr: 0, months: 3)
        #expect(up.rows.map(\.paymentCents) == [67, 67, 66])
    }

    @Test func paymentTargetFindsTheTerm() {
        let s = LoanCalculator.schedule(principalCents: 1_000_000, apr: 12, paymentCents: 88_849)
        #expect((12...13).contains(s.months) && !s.neverPaysOff)
        #expect(s.rows.last?.balanceCents == 0)
    }

    @Test func paymentBelowInterestNeverPaysOff() {
        // One month of interest is 100.00.
        let s = LoanCalculator.schedule(principalCents: 1_000_000, apr: 12, paymentCents: 10_000)
        #expect(s.neverPaysOff && s.rows.isEmpty)
        #expect(LoanCalculator.schedule(principalCents: 1_000_000, apr: 12, paymentCents: 0).neverPaysOff)
    }

    @Test func tinyPrincipalPaymentHitsTheHundredYearCap() {
        let s = LoanCalculator.schedule(principalCents: 1_000_000, apr: 12, paymentCents: 10_001)
        #expect(s.neverPaysOff)
        #expect(s.months == DebtPlanner.maxMonths)
    }

    @Test func termIsCappedAtOneHundredYears() {
        let s = LoanCalculator.schedule(principalCents: 100_000, apr: 0, months: 5_000)
        #expect(s.months == DebtPlanner.maxMonths && !s.neverPaysOff)
        #expect(s.totalPaidCents == 100_000)
    }

    @Test func hugePrincipalIsClamped() {
        let s = LoanCalculator.schedule(principalCents: Int.max, apr: 0, months: 12)
        #expect(s.totalPaidCents == 1_000_000_000_000_000)
    }

    @Test func zeroPrincipalIsEmpty() {
        let s = LoanCalculator.schedule(principalCents: 0, apr: 10, months: 12)
        #expect(s.rows.isEmpty && s.paymentCents == 0 && !s.neverPaysOff)
    }
}
