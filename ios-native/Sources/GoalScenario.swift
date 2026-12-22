import Foundation

/// A temporary what-if for a goal. It never changes the stored goal or the budget.
enum GoalScenario {
    struct Result: Equatable {
        let monthlyCents: Int
        let months: Int?
        let finish: Date?
    }

    static func project(goal: Goal, monthlyExtraCents: Int, incomeDropCents: Int, debtIncreaseCents: Int, now: Date = Date(), calendar: Calendar = .current) -> Result {
        let remaining = max(0, goal.targetCents - goal.currentCents)
        guard remaining > 0 else { return Result(monthlyCents: 0, months: 0, finish: now) }
        let baseline = max(0, Cents.from(goal.monthlyNeeded(now: now, calendar: calendar) ?? 0))
        let monthly = max(0, baseline + max(0, monthlyExtraCents) - max(0, incomeDropCents) - max(0, debtIncreaseCents))
        guard monthly > 0 else { return Result(monthlyCents: 0, months: nil, finish: nil) }
        let months = (remaining + monthly - 1) / monthly
        return Result(monthlyCents: monthly, months: months, finish: calendar.date(byAdding: .month, value: months, to: now))
    }
}
