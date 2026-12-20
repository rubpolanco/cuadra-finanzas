import Testing
@testable import Cuadra

struct SettlePaymentsTests {
    private func pay(_ from: String, _ to: String, _ cents: Int) -> Settlement { Settlement(id: nil, householdId: "h", from: from, to: to, amountCents: cents, date: "2026-12-20") }

    @Test func ships_disabled() { #expect(SettleUpPayments.enabled == false) }

    @Test func fullPaymentClosesTheBooks() {
        // a paid 100, b and c owe 33/34 each: a is owed 66/67.
        let paid = [(user: "a", cents: 10_000)]
        let members = ["a", "b", "c"]
        let balances = SettleUp.balances(paid: paid, members: members)
        let open = SettleUp.payments(balances)
        let settlements = open.map { pay($0.from, $0.to, $0.cents) }
        #expect(SettleUpPayments.remaining(paid: paid, settlements: settlements, members: members).isEmpty)
    }
    @Test func partialPaymentLeavesTheRest() {
        let paid = [(user: "a", cents: 10_000)]
        let rest = SettleUpPayments.remaining(paid: paid, settlements: [pay("b", "a", 1_000)], members: ["a", "b"])
        #expect(rest == [SettleUp.Payment(from: "b", to: "a", cents: 4_000)])
    }
    @Test func balancesStillSumToZero() {
        let result = SettleUpPayments.applying([pay("b", "a", 700), pay("c", "a", 300)], to: ["a": 6_000, "b": -3_000, "c": -3_000])
        #expect(result.values.reduce(0, +) == 0)
        #expect(result["a"] == 5_000)
    }
    @Test func overpaymentFlipsTheDirection() {
        let rest = SettleUpPayments.remaining(paid: [(user: "a", cents: 1_000)], settlements: [pay("b", "a", 800)], members: ["a", "b"])
        #expect(rest == [SettleUp.Payment(from: "a", to: "b", cents: 300)])
    }
    @Test func ignoresBadRows() {
        let base = ["a": 100, "b": -100]
        #expect(SettleUpPayments.applying([pay("a", "a", 50), pay("a", "b", 0), pay("a", "b", -5)], to: base) == base)
    }
    @Test func validatesBeforeRecording() {
        #expect(SettleUpPayments.problem(from: "a", to: "b", cents: 0, members: ["a", "b"]) == .notPositive)
        #expect(SettleUpPayments.problem(from: "a", to: "a", cents: 5, members: ["a"]) == .samePerson)
        #expect(SettleUpPayments.problem(from: "a", to: "z", cents: 5, members: ["a", "b"]) == .notMember)
        #expect(SettleUpPayments.problem(from: "a", to: "b", cents: 5, members: ["a", "b"]) == nil)
    }
}
