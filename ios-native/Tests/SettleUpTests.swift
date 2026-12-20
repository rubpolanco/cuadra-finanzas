import Testing
@testable import Cuadra

@Suite struct SettleUpTests {
    @Test func twoPeopleOnePayer() {
        let b = SettleUp.balances(paid: [("a", 10_000)], members: ["a", "b"])
        #expect(b == ["a": 5_000, "b": -5_000])
        #expect(SettleUp.payments(b) == [.init(from: "b", to: "a", cents: 5_000)])
    }

    @Test func evenSpendingNeedsNoPayment() {
        let b = SettleUp.balances(paid: [("a", 3_000), ("b", 3_000)], members: ["a", "b"])
        #expect(SettleUp.payments(b).isEmpty)
    }

    @Test func balancesAlwaysSumToZeroEvenWithLeftoverCents() {
        let b = SettleUp.balances(paid: [("a", 1_000), ("b", 1), ("c", 0)], members: ["a", "b", "c"])
        #expect(b.values.reduce(0, +) == 0)
        let order = SettleUp.balances(paid: [("b", 1), ("a", 1_000)], members: ["c", "b", "a"])
        #expect(order == b)
    }

    @Test func aPayerWhoLeftStillCounts() {
        let b = SettleUp.balances(paid: [("gone", 6_000)], members: ["a", "b"])
        #expect(b.values.reduce(0, +) == 0 && b["gone"] == 4_000)
        #expect(SettleUp.payments(b).reduce(0) { $0 + $1.cents } == 4_000)
    }

    @Test func threePeopleClearInTwoPayments() {
        let b = SettleUp.balances(paid: [("a", 9_000)], members: ["a", "b", "c"])
        let pay = SettleUp.payments(b)
        #expect(pay.count == 2 && pay.allSatisfy { $0.to == "a" && $0.cents == 3_000 })
    }

    @Test func noExpensesNoPayments() {
        #expect(SettleUp.payments(SettleUp.balances(paid: [], members: ["a", "b"])).isEmpty)
        #expect(SettleUp.balances(paid: [], members: []).isEmpty)
    }
}
