import Testing
@testable import Cuadra

@Suite struct QuickAmountsTests {
    @Test func goalOffersStepsBelowWhatIsLeftThenTheRemainder() {
        #expect(QuickAmounts.goal(remaining: 1_200) == [500, 1_000, 1_200])
        #expect(QuickAmounts.goal(remaining: 400) == [400])
    }
    @Test func goalWithNothingLeftKeepsTheFixedSteps() {
        #expect(QuickAmounts.goal(remaining: 0) == [500, 1_000, 5_000])
    }
    @Test func debtOffersMinimumHalfAndFull() {
        #expect(QuickAmounts.debt(minimum: 100, balance: 1_000) == [100, 500, 1_000])
    }
    @Test func debtSkipsHalfWhenMinimumIsAlreadyAbove() {
        #expect(QuickAmounts.debt(minimum: 800, balance: 1_000) == [800, 1_000])
    }
    @Test func debtNeverOffersMoreThanIsOwed() {
        #expect(QuickAmounts.debt(minimum: 1_200, balance: 1_000) == [1_000])
        #expect(QuickAmounts.debt(minimum: 100, balance: 100) == [100])
    }
    @Test func debtWithoutMinimumOffersHalfAndFull() {
        #expect(QuickAmounts.debt(minimum: 0, balance: 1_000) == [500, 1_000])
    }
    @Test func paidOffDebtOffersNothing() {
        #expect(QuickAmounts.debt(minimum: 100, balance: 0).isEmpty)
    }
    @Test func textDropsDecimalsOnWholeAmounts() {
        #expect(QuickAmounts.text(500) == "500")
        #expect(QuickAmounts.text(12.5) == "12.50")
    }
    @Test func amountValueAcceptsCommaDecimal() {
        #expect(amountValue("12,5") == 12.5)
        #expect(amountValue("abc") == 0)
    }
}
