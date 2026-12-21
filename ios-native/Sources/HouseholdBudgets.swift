import Foundation

/// Household budget, level 2: a planned amount per category and month that every member of a household sees and edits.
/// Off until the SQL in docs/migrations/2027-01-household-budgets.sql has been run by hand. While off nothing is fetched, queued, uploaded or shown.
enum HouseholdBudgets {
    static let enabled = true
    static let path = "/rest/v1/household_budgets"

    struct Row: Identifiable, Codable, Hashable {
        var id: String?
        var householdId: String
        var category: String
        /// First day of the month, "yyyy-MM-01".
        var month: String
        var plannedCents: Int
        /// Nil once the member who last edited the line has left; the line stays for the others.
        var updatedBy: String?
        enum CodingKeys: String, CodingKey { case id, householdId = "household_id", category, month, plannedCents = "planned_cents", updatedBy = "updated_by" }
    }

    struct Line: Equatable, Identifiable {
        let category: String
        let plannedCents: Int
        let spentCents: Int
        var id: String { category }
        var isOver: Bool { plannedCents > 0 && spentCents > plannedCents }
    }

    static func monthStart(_ monthPrefix: String) -> String { monthPrefix + "-01" }

    /// The row the server stores; the app sends it as an upsert keyed on household, category and month.
    static func payload(id: String, householdId: String, category: String, monthPrefix: String, plannedCents: Int, uid: String) -> [String: Any] {
        ["id": id, "household_id": householdId, "category": category, "month": monthStart(monthPrefix), "planned_cents": max(plannedCents, 0), "updated_by": uid]
    }

    /// Plan against what the household has spent, per category, for one month. Categories with neither are left out.
    static func lines(rows: [Row], expenses: [SharedExpense], householdId: String, monthPrefix: String) -> [Line] {
        var planned: [String: Int] = [:]
        for row in rows where row.householdId == householdId && row.month == monthStart(monthPrefix) { planned[row.category] = row.plannedCents }
        var spent: [String: Int] = [:]
        for e in expenses where e.householdId == householdId && e.date.hasPrefix(monthPrefix) { spent[e.category, default: 0] += e.amountCents }
        return Set(planned.keys).union(spent.keys).sorted().map { Line(category: $0, plannedCents: planned[$0] ?? 0, spentCents: spent[$0] ?? 0) }
            .filter { $0.plannedCents > 0 || $0.spentCents > 0 }
    }
}

extension Store {
    /// Saves one line locally, then queues an upsert on (household_id, category, month). Does nothing while the flag is off.
    @discardableResult
    func saveHouseholdBudget(category: String, monthPrefix: String, plannedCents: Int, enabled: Bool = HouseholdBudgets.enabled) async -> Bool {
        guard enabled, let householdId = activeHouseholdId, !isDemo, let uid = client.userId else { return false }
        let month = HouseholdBudgets.monthStart(monthPrefix)
        let existing = householdBudgets.first { $0.householdId == householdId && $0.category == category && $0.month == month }
        let id = existing?.id ?? UUID().uuidString
        let row = HouseholdBudgets.Row(id: id, householdId: householdId, category: category, month: month, plannedCents: max(plannedCents, 0), updatedBy: uid)
        if let i = householdBudgets.firstIndex(where: { $0.id == id }) { householdBudgets[i] = row } else { householdBudgets.append(row) }
        await queue("POST", HouseholdBudgets.path, HouseholdBudgets.payload(id: id, householdId: householdId, category: category, monthPrefix: monthPrefix, plannedCents: plannedCents, uid: uid), upsert: true)
        return true
    }

    var hasPendingHouseholdBudgetWrites: Bool { outbox.contains { $0.path.hasPrefix(HouseholdBudgets.path) } }

    /// Downloads the household's lines. Does nothing while the flag is off.
    func refreshHouseholdBudgets(enabled: Bool = HouseholdBudgets.enabled) async {
        // A line saved a moment ago may still be waiting to upload; the server's older copy must not replace it.
        guard enabled, let householdId = activeHouseholdId, !isDemo, client.userId != nil, !hasPendingHouseholdBudgetWrites else { return }
        if let rows = try? await client.fetchHouseholdBudgets(householdId: householdId) { householdBudgets = rows }
    }
}
