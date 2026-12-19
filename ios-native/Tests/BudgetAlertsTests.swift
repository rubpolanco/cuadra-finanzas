import Testing
@testable import Cuadra

/// Synthetic data only.
@MainActor @Suite struct BudgetAlertsTests {
    @Test func levelsStartAtEightyAndOneHundredPercent() {
        #expect(BudgetAlerts.level(spent: 79.99, available: 100) == nil)
        #expect(BudgetAlerts.level(spent: 80, available: 100) == .warning)
        #expect(BudgetAlerts.level(spent: 99.99, available: 100) == .warning)
        #expect(BudgetAlerts.level(spent: 100, available: 100) == .over)
        #expect(BudgetAlerts.level(spent: 250, available: 100) == .over)
    }

    @Test func nothingPlannedOrSpentNeverAlerts() {
        #expect(BudgetAlerts.level(spent: 50, available: 0) == nil)
        #expect(BudgetAlerts.level(spent: 0, available: 100) == nil)
        #expect(BudgetAlerts.level(spent: 10, available: -5) == nil)
    }

    private func line(_ category: String, spent: Double, available: Double = 100) -> BudgetAlerts.Line { .init(category: category, available: available, spent: spent) }

    @Test func eachLevelFiresOncePerCategoryPerMonth() {
        let month = "2026-12"
        var sent: [String: Int] = [:]
        #expect(BudgetAlerts.pending([line("Salud", spent: 85)], month: month, sent: sent).map(\.level) == [.warning])
        sent["2026-12|Salud"] = 80
        #expect(BudgetAlerts.pending([line("Salud", spent: 90)], month: month, sent: sent).isEmpty)
        #expect(BudgetAlerts.pending([line("Salud", spent: 105)], month: month, sent: sent).map(\.level) == [.over])
        sent["2026-12|Salud"] = 100
        #expect(BudgetAlerts.pending([line("Salud", spent: 300)], month: month, sent: sent).isEmpty)
    }

    @Test func jumpingPastOneHundredSendsOneAlert() {
        #expect(BudgetAlerts.pending([line("Ocio", spent: 150)], month: "2026-12", sent: [:]).map(\.level) == [.over])
    }

    @Test func aNewMonthStartsClean() {
        #expect(BudgetAlerts.pending([line("Salud", spent: 90)], month: "2027-01", sent: ["2026-12|Salud": 100]).map(\.level) == [.warning])
    }

    @Test func categoriesAreIndependent() {
        let result = BudgetAlerts.pending([line("Salud", spent: 90), line("Ocio", spent: 10), line("Vivienda", spent: 120)], month: "2026-12", sent: ["2026-12|Salud": 80])
        #expect(result.map(\.category) == ["Vivienda"])
    }

    @Test func hiddenAlertsCarryNoAmountsOrPercent() {
        let alert = BudgetAlerts.Alert(category: "Salud", level: .warning, available: 4_500, spent: 3_900)
        let hidden = BudgetAlerts.content(alert, hidden: true) { "RD$\(Int($0))" }
        #expect(hidden.body.isEmpty)
        #expect(!hidden.title.contains("%") && !hidden.title.contains("RD$"))
        let shown = BudgetAlerts.content(alert, hidden: false) { "RD$\(Int($0))" }
        #expect(shown.body.contains("RD$3900") && shown.body.contains("87"))
    }
}
