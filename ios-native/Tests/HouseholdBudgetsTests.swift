import Foundation
import Testing
@testable import Cuadra

@Suite(.serialized) @MainActor
struct HouseholdBudgetsTests {
    private func row(_ cat: String, _ cents: Int, household: String = "h1", month: String = "2027-01-01") -> HouseholdBudgets.Row {
        HouseholdBudgets.Row(id: UUID().uuidString, householdId: household, category: cat, month: month, plannedCents: cents, updatedBy: "u1")
    }
    private func expense(_ cat: String, _ cents: Int, day: String = "2027-01-10", household: String = "h1") -> SharedExpense {
        SharedExpense(id: UUID().uuidString, householdId: household, merchant: "x", category: cat, amountCents: cents, date: day, paidBy: "u1")
    }

    @Test func flagIsOn() { #expect(HouseholdBudgets.enabled == true) }

    @Test func flagOffSendsNothing() async {
        let s = Store(); s.isDemo = false
        s.activeHouseholdId = "h1"
        #expect(await s.saveHouseholdBudget(category: "Hogar", monthPrefix: "2027-01", plannedCents: 5_000, enabled: false) == false)
        #expect(s.householdBudgets.isEmpty && s.outbox.isEmpty)
        await s.refreshHouseholdBudgets(enabled: false)
        #expect(s.householdBudgets.isEmpty)
        var b = Backup(createdAt: "", baseCurrency: "", country: "", rates: [:], month: "2027-01", lastMonth: "2026-12")
        b.households = [Household(id: "h1", name: "Casa", ownerId: "u1", inviteCode: "ABC")]
        b.householdBudgets = [row("Hogar", 5_000)]
        #expect(!b.uploadBatches(uid: "u1", householdBudgetsEnabled: false).contains { $0.path == HouseholdBudgets.path })
    }

    @Test func uploadOnlyOwnedGroupsWhenOn() {
        var b = Backup(createdAt: "", baseCurrency: "", country: "", rates: [:], month: "2027-01", lastMonth: "2026-12")
        b.households = [Household(id: "h1", name: "Casa", ownerId: "u1", inviteCode: "A"), Household(id: "h2", name: "Otra", ownerId: "u2", inviteCode: "B")]
        b.householdBudgets = [row("Hogar", 5_000), row("Salud", 1_000, household: "h2")]
        let rows = b.uploadBatches(uid: "u1", householdBudgetsEnabled: true).first { $0.path == HouseholdBudgets.path }?.rows ?? []
        #expect(rows.count == 1 && rows[0]["household_id"] as? String == "h1" && rows[0]["user_id"] == nil)
        #expect(rows[0]["planned_cents"] as? Int == 5_000 && rows[0]["updated_by"] as? String == "u1")
    }

    @Test func upsertKeyAndDedupe() {
        #expect(SupabaseClient.upsertPath(HouseholdBudgets.path) == "/rest/v1/household_budgets?on_conflict=household_id,category,month")
        #expect(SupabaseClient.upsertPath("/rest/v1/budgets") == "/rest/v1/budgets?on_conflict=user_id,month,category")
        let p1 = HouseholdBudgets.payload(id: "a", householdId: "h1", category: "Hogar", monthPrefix: "2027-01", plannedCents: 100, uid: "u")
        let p2 = HouseholdBudgets.payload(id: "a", householdId: "h1", category: "Hogar", monthPrefix: "2027-01", plannedCents: 200, uid: "u")
        let p3 = HouseholdBudgets.payload(id: "b", householdId: "h2", category: "Hogar", monthPrefix: "2027-01", plannedCents: 300, uid: "u")
        let out = SupabaseClient.dedupedBudgetRows([p1, p2, p3])
        #expect(out.count == 2 && out[0]["planned_cents"] as? Int == 200 && out[1]["household_id"] as? String == "h2")
        #expect(p1["month"] as? String == "2027-01-01")
    }

    @Test func linesComparePlanAndSharedSpending() {
        let lines = HouseholdBudgets.lines(rows: [row("Hogar", 10_000), row("Salud", 500, month: "2026-12-01")], expenses: [expense("Hogar", 6_000), expense("Hogar", 5_000), expense("Comida", 700), expense("Comida", 900, day: "2026-12-31")], householdId: "h1", monthPrefix: "2027-01")
        #expect(lines == [.init(category: "Comida", plannedCents: 0, spentCents: 700), .init(category: "Hogar", plannedCents: 10_000, spentCents: 11_000)])
        #expect(lines[1].isOver && !lines[0].isOver)
    }

    @Test func backupFieldIsOptionalAndRoundTrips() throws {
        var b = Backup(createdAt: "", baseCurrency: "", country: "", rates: [:], month: "2027-01", lastMonth: "2026-12")
        #expect(try String(data: JSONEncoder().encode(b), encoding: .utf8)?.contains("householdBudgets") == false)
        b.householdBudgets = [row("Hogar", 1)]
        let back = try #require(Backup.decode(try JSONEncoder().encode(b)))
        #expect(back.householdBudgets == b.householdBudgets)
    }
}
