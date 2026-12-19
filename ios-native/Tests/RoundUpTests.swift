import Testing
@testable import Cuadra

@Suite struct RoundUpTests {
    @Test func roundsUpToTheNextPeso() {
        #expect(RoundUp.amount(expenseCents: 18_740) == 60)
    }

    @Test func fortyCentsLeftSavesSixty() {
        #expect(RoundUp.amount(expenseCents: 18_760) == 40)
    }

    @Test func aWholePesoSavesNothing() {
        #expect(RoundUp.amount(expenseCents: 19_000) == 0)
        #expect(RoundUp.amount(expenseCents: 100) == 0)
    }

    @Test func centEdges() {
        #expect(RoundUp.amount(expenseCents: 1) == 99)
        #expect(RoundUp.amount(expenseCents: 99) == 1)
        #expect(RoundUp.amount(expenseCents: 101) == 99)
        #expect(RoundUp.amount(expenseCents: 0) == 0)
    }

    @Test func signDoesNotMatter() {
        #expect(RoundUp.amount(expenseCents: -18_740) == 60)
    }

    @Test func stopsAtTheGoalTarget() {
        #expect(RoundUp.capped(260, current: 99_900, target: 100_000) == 100)
    }

    @Test func nothingLeftForAFullGoal() {
        #expect(RoundUp.capped(260, current: 100_000, target: 100_000) == 0)
        #expect(RoundUp.capped(260, current: 120_000, target: 100_000) == 0)
    }

    @Test func fullRoundUpFitsWhenThereIsRoom() {
        #expect(RoundUp.capped(260, current: 0, target: 100_000) == 260)
    }
}
