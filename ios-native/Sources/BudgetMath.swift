import Foundation

enum BudgetMath {
    /// Envelope rollover: what was left of last month's plan moves into this month. Overspending does not carry as debt.
    /// shortcut: last month's plan is assumed equal to this month's, because only the current month's rows are stored. Upgrade if per-month plans are kept.
    static func carryIn(rollover: Bool, planned: Double, spentLastMonth: Double) -> Double {
        guard rollover, planned > 0 else { return 0 }
        return max(0, planned - spentLastMonth)
    }
}
