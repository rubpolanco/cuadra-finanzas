import Foundation

/// What happened in one month, from plain transactions. No store, so the numbers can be tested.
enum MonthSummary {
    struct Summary: Equatable {
        var income = 0.0
        var spent = 0.0
        var saved: Double { income - spent }
        /// Whole percent of income kept; nil with no income.
        var savingsRate: Int?
        /// Change in spending against the month before, whole percent; nil when that month had none.
        var spendingChange: Int?
        var topCategories: [Category] = []
        var biggest: Expense?
        var count = 0
        var isEmpty: Bool { count == 0 }
    }
    struct Category: Equatable { let name: String; let amount: Double; let share: Int }
    struct Expense: Equatable { let merchant: String; let amount: Double }

    static func make(_ transactions: [Tx], month: String, previous: String, convert: Aggregates.Convert) -> Summary {
        let inMonth = transactions.filter { $0.occurredOn.hasPrefix(month) }
        let totals = Aggregates.totals(inMonth, convert: convert)
        var summary = Summary(income: totals.income, spent: totals.spent, count: inMonth.count)
        summary.savingsRate = Aggregates.savingsRate(totals)
        let before = Aggregates.totals(transactions, monthPrefix: previous, convert: convert)
        summary.spendingChange = Aggregates.spendingChange(spent: totals.spent, previous: before.spent)
        summary.topCategories = Aggregates.spentByCategory(inMonth, convert: convert).prefix(3).map { item in
            Category(name: item.name, amount: item.value, share: totals.spent > 0 ? Int((item.value / totals.spent * 100).rounded()) : 0)
        }
        summary.biggest = inMonth.filter { $0.amount < 0 }
            .map { Expense(merchant: $0.merchant, amount: convert(abs($0.amount), $0.currency)) }
            .max { $0.amount < $1.amount }
        return summary
    }

    /// 9:00 on the 1st of each coming month, so the note can say last month's summary is ready.
    static func fireDates(after now: Date, months: Int = 12, calendar: Calendar = .current) -> [Date] {
        guard let thisMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) else { return [] }
        return (1...(months + 1)).compactMap { offset in
            calendar.date(byAdding: .month, value: offset, to: thisMonth).flatMap { calendar.date(bySettingHour: 9, minute: 0, second: 0, of: $0) }
        }.filter { $0 > now }.prefix(months).map { $0 }
    }
}
