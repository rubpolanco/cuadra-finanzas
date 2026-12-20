import Foundation

/// A calendar year in the base currency, from plain transactions. No store, so the numbers can be tested.
/// It is a summary of what was recorded, not tax advice: the deductible block only adds up what the user marked.
struct YearSummary: Equatable {
    struct Month: Equatable { let month: Int; let incomeCents: Int; let expenseCents: Int }
    struct Item: Equatable { let name: String; let cents: Int; let share: Int }
    struct Expense: Equatable { let merchant: String; let category: String; let date: String; let cents: Int }
    struct Deductible: Equatable { var totalCents = 0; var count = 0; var byCategory: [Item] = [] }

    var year: Int
    var incomeCents = 0
    var expenseCents = 0
    /// Whole percent of income kept (toward zero); nil with no income.
    var savingsRate: Int?
    var topCategories: [Item] = []
    var topMerchants: [Item] = []
    /// Always 12 entries, January first.
    var months: [Month] = []
    var biggest: [Expense] = []
    var deductible = Deductible()
    var transactionCount = 0
    var missingCurrencies: [String] = []
    var excludedCount = 0
    var savedCents: Int { incomeCents - expenseCents }
    var isEmpty: Bool { transactionCount == 0 }

    static let deductibleTag = "deducible"
    static let topCount = 5

    static func make(year: Int, transactions: [Tx], deductibleCategories: Set<String> = [], convert: (Int, String) -> Int?) -> YearSummary {
        var summary = YearSummary(year: year)
        var query = ReportQuery()
        query.range = .custom
        query.customFrom = DayMath.string(year, 1, 1)
        query.customTo = DayMath.string(year, 12, 31)
        query.kind = .both
        query.groupBy = .month
        let byMonth = ReportRunner.run(query, transactions: transactions, convert: convert)
        summary.incomeCents = byMonth.incomeCents
        summary.expenseCents = byMonth.expenseCents
        summary.transactionCount = byMonth.transactionCount
        summary.missingCurrencies = byMonth.missingCurrencies
        summary.excludedCount = byMonth.excludedCount
        if byMonth.incomeCents > 0 { summary.savingsRate = (byMonth.incomeCents - byMonth.expenseCents) * 100 / byMonth.incomeCents }
        let rows = Dictionary(uniqueKeysWithValues: byMonth.rows.map { ($0.key, $0) })
        summary.months = (1...12).map { m in
            let row = rows[String(DayMath.string(year, m, 1).prefix(7))]
            return Month(month: m, incomeCents: row?.incomeCents ?? 0, expenseCents: row?.expenseCents ?? 0)
        }
        query.kind = .expense
        func top(_ group: ReportGroup) -> [Item] {
            query.groupBy = group
            return ReportRunner.run(query, transactions: transactions, convert: convert).rows.prefix(topCount).map {
                Item(name: $0.key, cents: $0.expenseCents, share: byMonth.expenseCents > 0 ? ($0.expenseCents * 100 + byMonth.expenseCents / 2) / byMonth.expenseCents : 0)
            }
        }
        summary.topCategories = top(.category)
        summary.topMerchants = top(.merchant)

        var expenses: [Expense] = []
        var byCategory: [String: Int] = [:]
        for tx in transactions where tx.amountCents < 0 && tx.occurredOn.hasPrefix(String(format: "%04d-", year)) {
            let day = String(tx.occurredOn.prefix(10))
            guard DayMath.parse(day) != nil, let whole = convert(-tx.amountCents, tx.currency) else { continue }
            expenses.append(Expense(merchant: tx.merchant, category: tx.category, date: day, cents: whole))
            let tagged = (tx.tags ?? []).contains { $0.compare(deductibleTag, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            var hit = false
            for part in TxParts.parts(tx) where tagged || deductibleCategories.contains(part.category) {
                guard let cents = convert(part.cents, tx.currency) else { continue }
                byCategory[part.category, default: 0] += cents
                summary.deductible.totalCents += cents
                hit = true
            }
            if hit { summary.deductible.count += 1 }
        }
        summary.biggest = Array(expenses.sorted { $0.cents != $1.cents ? $0.cents > $1.cents : $0.date < $1.date }.prefix(topCount))
        let total = summary.deductible.totalCents
        summary.deductible.byCategory = byCategory.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { Item(name: $0.key, cents: $0.value, share: total > 0 ? ($0.value * 100 + total / 2) / total : 0) }
        return summary
    }
}
