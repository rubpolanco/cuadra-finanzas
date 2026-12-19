import Testing
@testable import Cuadra

@Suite struct BudgetUpsertTests {
    @Test func budgetUpsertNamesItsUniqueKey() {
        #expect(SupabaseClient.upsertPath("/rest/v1/budgets") == "/rest/v1/budgets?on_conflict=user_id,month,category")
    }

    @Test func otherPathsAreUntouched() {
        #expect(SupabaseClient.upsertPath("/rest/v1/transactions") == "/rest/v1/transactions")
        #expect(SupabaseClient.upsertPath("/rest/v1/budgets?id=eq.1") == "/rest/v1/budgets?id=eq.1")
    }

    @Test func repeatedLinesKeepTheLatest() {
        let rows: [[String: Any]] = [
            ["month": "2026-12", "category": "Vivienda", "planned_cents": 100],
            ["month": "2026-12", "category": "Salud", "planned_cents": 50],
            ["month": "2026-12", "category": "Vivienda", "planned_cents": 300],
        ]
        let result = SupabaseClient.dedupedBudgetRows(rows)
        #expect(result.count == 2)
        #expect(result.first { $0["category"] as? String == "Vivienda" }?["planned_cents"] as? Int == 300)
    }

    @Test func differentMonthsAreDifferentRows() {
        let rows: [[String: Any]] = [["month": "2026-11", "category": "Salud"], ["month": "2026-12", "category": "Salud"]]
        #expect(SupabaseClient.dedupedBudgetRows(rows).count == 2)
    }
}
