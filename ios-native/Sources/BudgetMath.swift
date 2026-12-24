import Foundation

enum BudgetMath {
    /// A display-only recommendation from completed months. The result stays in whole cents
    /// so a suggestion can be applied without changing the app's money representation.
    static func averageCents(_ samples: [Int]) -> Int? {
        guard !samples.isEmpty else { return nil }
        let total = samples.reduce(0, +)
        return Int((Double(total) / Double(samples.count)).rounded())
    }

    /// Envelope rollover: what was left of last month's plan moves into this month. Overspending does not carry as debt.
    /// Callers pass last month's saved plan, or this month's when last month was never saved.
    static func carryIn(rollover: Bool, planned: Double, spentLastMonth: Double) -> Double {
        guard rollover, planned > 0 else { return 0 }
        return max(0, planned - spentLastMonth)
    }

    /// Cents typed for one plan line: a comma or dot decimal mark, never negative, huge input held in range, anything unreadable is 0.
    static func plannedCents(_ text: String) -> Int { max(0, Cents.from(typedAmount(text) ?? 0)) }

    enum AssignState: Equatable { case over, balanced, remaining }

    /// Where the plan stands against income: over-assigned, fully assigned, or money still to give a job. Display only.
    static func assignState(income: Double, planned: Double) -> AssignState {
        let left = income - planned
        return abs(left) < 0.005 ? .balanced : (left < 0 ? .over : .remaining)
    }
}
