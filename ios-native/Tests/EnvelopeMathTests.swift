import Testing
@testable import Cuadra

@Suite struct EnvelopeMathTests {
    private let plans = ["Alimentación": 20_000, "Transporte": 5_000, "Salud": 0]

    @Test func movesUnspentMoneyBetweenEnvelopes() throws {
        let next = try #require(EnvelopeMath.move(planned: plans, from: "Alimentación", to: "Transporte", cents: 4_000, available: 12_000))
        #expect(next["Alimentación"] == 16_000)
        #expect(next["Transporte"] == 9_000)
    }
    @Test func totalPlanDoesNotChange() throws {
        let next = try #require(EnvelopeMath.move(planned: plans, from: "Alimentación", to: "Salud", cents: 12_000, available: 12_000))
        #expect(next.values.reduce(0, +) == plans.values.reduce(0, +))
    }
    @Test func cannotMoveMoreThanIsLeft() {
        #expect(EnvelopeMath.move(planned: plans, from: "Alimentación", to: "Transporte", cents: 12_001, available: 12_000) == nil)
    }
    @Test func cannotMoveMoreThanTheBasePlan() {
        // Carried-in money makes more available than the plan itself; only the plan can move.
        #expect(EnvelopeMath.movable(planned: 5_000, available: 9_000) == 5_000)
    }
    @Test func overspentEnvelopeHasNothingToMove() {
        #expect(EnvelopeMath.movable(planned: 5_000, available: -300) == 0)
    }
    @Test func rejectsSameEnvelopeZeroAndNegative() {
        #expect(EnvelopeMath.move(planned: plans, from: "Salud", to: "Salud", cents: 1, available: 100) == nil)
        #expect(EnvelopeMath.move(planned: plans, from: "Alimentación", to: "Transporte", cents: 0, available: 12_000) == nil)
        #expect(EnvelopeMath.move(planned: plans, from: "Alimentación", to: "Transporte", cents: -5, available: 12_000) == nil)
    }
    @Test func rejectsUnknownEnvelope() {
        #expect(EnvelopeMath.move(planned: plans, from: "Alimentación", to: "Nada", cents: 100, available: 12_000) == nil)
    }
}
