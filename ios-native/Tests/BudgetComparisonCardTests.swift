import Testing
@testable import Cuadra

@Suite struct BudgetComparisonCardTests {
    @Test func changeKeepsDirectionAndMagnitude() {
        let line = BudgetComparisonLine(category: "Salud", currentCents: 12_500, previousCents: 10_000)
        #expect(line.deltaCents == 2_500)
        #expect(abs(line.deltaCents) == 2_500)
    }
}
