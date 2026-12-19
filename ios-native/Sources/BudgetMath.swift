import Foundation

enum BudgetMath {
    /// Envelope rollover: what was left of last month's plan moves into this month. Overspending does not carry as debt.
    /// Callers pass last month's saved plan, or this month's when last month was never saved.
    static func carryIn(rollover: Bool, planned: Double, spentLastMonth: Double) -> Double {
        guard rollover, planned > 0 else { return 0 }
        return max(0, planned - spentLastMonth)
    }
}
