import Foundation

/// Time spans a question can name. Resolved to whole days by `AskMath.range`.
enum AskPeriod: Equatable, Hashable {
    case today, week, thisMonth, lastMonth, year
    /// The last N days, today included.
    case days(Int)
    case month(year: Int, month: Int)
}

/// Inclusive "yyyy-MM-dd" bounds. Day strings compare correctly as text.
struct AskRange: Equatable {
    let from: String
    let to: String
}

/// Everything the assistant may read, as plain values. Built from the store by the screen, so the answers are testable.
struct AskData {
    var transactions: [Tx] = []
    var accounts: [Account] = []
    var budgets: [BudgetRow] = []
    var debts: [Debt] = []
    var goals: [Goal] = []
    var recurring: [RecurringItem] = []
    var subscriptionsMonthlyCents = 0
    /// Assets added by hand, in base cents. Zero when there are none, so net worth is accounts less debts as before.
    var assetsCents = 0
    var subscriptionCount = 0
    /// Open unusual charges of the last 14 days, from UnusualSpending.
    var unusual: [UnusualSpending.Finding] = []
    var safe: SafeToSpend.Breakdown? = nil
    /// The paycheck the planner would work on and its proposal. nil when no income is known.
    var paycheck: (check: PaycheckPlan.Paycheck, output: PaycheckPlan.Output)? = nil
    /// Currencies in use that have no exchange rate; they are counted 1 to 1 and the answer says so.
    var missingRates: Set<String> = []
    var now = Date()
    var calendar = Calendar.current
    var convert: Aggregates.Convert = { amount, _ in amount }
}

/// Lowercase, no accents, letters and digits only, single spaces. Used to match words in a question to names in the data.
enum AskText {
    static func fold(_ text: String) -> String {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var out = ""
        var lastSpace = true
        for ch in plain.unicodeScalars {
            if CharacterSet.alphanumerics.contains(ch) {
                out.unicodeScalars.append(ch)
                lastSpace = false
            } else if !lastSpace {
                out.append(" ")
                lastSpace = true
            }
        }
        if out.hasSuffix(" ") { out.removeLast() }
        return out
    }
}

/// Pure answer math on whole cents in the base currency. No store, no UI, no text.
enum AskMath {
    // MARK: Dates

    private static func key(_ year: Int, _ month: Int, _ day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    private static func parts(_ date: Date, _ calendar: Calendar) -> (year: Int, month: Int, day: Int) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    static func daysInMonth(year: Int, month: Int, calendar: Calendar) -> Int {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let count = calendar.range(of: .day, in: .month, for: first)?.count else { return 30 }
        return count
    }

    static func previousMonth(year: Int, month: Int) -> (year: Int, month: Int) {
        month <= 1 ? (year - 1, 12) : (year, month - 1)
    }

    /// First day through `through` (default the last day) of one month; the day is held inside the month.
    static func monthRange(year: Int, month: Int, through: Int? = nil, calendar: Calendar) -> AskRange? {
        guard (1...12).contains(month), (1900...2200).contains(year) else { return nil }
        let count = daysInMonth(year: year, month: month, calendar: calendar)
        let last = min(max(through ?? count, 1), count)
        return AskRange(from: key(year, month, 1), to: key(year, month, last))
    }

    /// Whole days of the period. nil for a month or year that cannot exist.
    static func range(_ period: AskPeriod, now: Date, calendar: Calendar) -> AskRange? {
        let today = parts(now, calendar)
        let todayKey = key(today.year, today.month, today.day)
        switch period {
        case .today:
            return AskRange(from: todayKey, to: todayKey)
        case .week:
            return range(.days(7), now: now, calendar: calendar)
        case .days(let n):
            let count = min(max(n, 1), 366)
            guard let start = calendar.date(byAdding: .day, value: -(count - 1), to: now) else { return nil }
            let s = parts(start, calendar)
            return AskRange(from: key(s.year, s.month, s.day), to: todayKey)
        case .thisMonth:
            return monthRange(year: today.year, month: today.month, calendar: calendar)
        case .lastMonth:
            let p = previousMonth(year: today.year, month: today.month)
            return monthRange(year: p.year, month: p.month, calendar: calendar)
        case .year:
            return AskRange(from: key(today.year, 1, 1), to: key(today.year, 12, 31))
        case .month(let year, let month):
            return monthRange(year: year, month: month, calendar: calendar)
        }
    }

    // MARK: Money

    /// Magnitude of one transaction in the base currency, whole cents. The conversion is linear, so cents go through it as is.
    static func cents(_ tx: Tx, _ data: AskData) -> Int {
        Cents.clamped(data.convert(Double(tx.amountCents.magnitude), tx.currency))
    }

    /// The category and the ones its budget line groups; nil for no category filter.
    static func categoryNames(_ category: String?) -> Set<String>? {
        category.map { Set(Catalog.budgetCategories(for: $0) + [$0]) }
    }

    /// True when the transaction, or any part of its split, is in `names`.
    static func touches(_ tx: Tx, _ names: Set<String>) -> Bool {
        if tx.splits?.isEmpty == false { return TxParts.parts(tx).contains { names.contains($0.category) } }
        return names.contains(tx.category)
    }

    /// Magnitude of the parts of `tx` that are in `names`, base cents. The whole transaction when `names` is nil or it has no usable splits.
    static func cents(_ tx: Tx, in names: Set<String>?, _ data: AskData) -> Int {
        guard let names, tx.splits != nil,
              let parts = Aggregates.splitParts(tx, toBase: { Cents.clamped(data.convert(Double($0), tx.currency)) }) else { return cents(tx, data) }
        return parts.reduce(0) { names.contains($1.category) ? $0 + $1.cents : $0 }
    }

    static func rows(_ data: AskData, _ range: AskRange, category: String? = nil, merchant: String? = nil) -> [Tx] {
        let names = categoryNames(category)
        let wanted: String? = merchant.map { AskText.fold($0) }
        return data.transactions.filter { tx in
            let day = String(tx.occurredOn.prefix(10))
            guard day >= range.from, day <= range.to else { return false }
            if let names, !touches(tx, names) { return false }
            if let wanted, !wanted.isEmpty, !AskText.fold(tx.merchant).contains(wanted) { return false }
            return true
        }
    }

    /// `names` limits a split transaction to its parts in those categories; whole transactions and nil count in full.
    static func spentCents(_ rows: [Tx], _ data: AskData, in names: Set<String>? = nil) -> Int {
        rows.filter { $0.amountCents < 0 }.reduce(0) { $0 + cents($1, in: names, data) }
    }

    static func incomeCents(_ rows: [Tx], _ data: AskData, in names: Set<String>? = nil) -> Int {
        rows.filter { $0.amountCents >= 0 }.reduce(0) { $0 + cents($1, in: names, data) }
    }

    /// Spending after refunds: money coming back in the same filtered rows reduces it, never below zero.
    static func netSpentCents(_ rows: [Tx], _ data: AskData, in names: Set<String>? = nil) -> Int {
        max(0, spentCents(rows, data, in: names) - incomeCents(rows, data, in: names))
    }

    /// Spending per name (category or merchant), largest first, ties by name. Expenses only.
    static func ranked(_ rows: [Tx], by key: KeyPath<Tx, String>, _ data: AskData) -> [(name: String, cents: Int)] {
        var sums: [String: Int] = [:]
        // Category is the one dimension a split divides: each part counts in its own category.
        let byCategory = key == \Tx.category
        for tx in rows where tx.amountCents < 0 {
            if byCategory, tx.splits != nil, let parts = Aggregates.splitParts(tx, toBase: { Cents.clamped(data.convert(Double($0), tx.currency)) }) {
                for part in parts { sums[part.category, default: 0] += part.cents }
            } else { sums[tx[keyPath: key], default: 0] += cents(tx, data) }
        }
        let list: [(name: String, cents: Int)] = sums.map { (name: $0.key, cents: $0.value) }
        return list.sorted { $0.cents != $1.cents ? $0.cents > $1.cents : $0.name < $1.name }
    }

    /// The single largest expense; the most recent wins a tie.
    static func largestExpense(_ rows: [Tx], _ data: AskData) -> (tx: Tx, cents: Int)? {
        var best: (tx: Tx, cents: Int)?
        for tx in rows where tx.amountCents < 0 {
            let value = cents(tx, data)
            if let current = best, value < current.cents || (value == current.cents && tx.occurredOn <= current.tx.occurredOn) { continue }
            best = (tx, value)
        }
        return best
    }

    /// Currencies among `currencies` that have no rate, excluding the base.
    static func missing(_ currencies: [String], _ data: AskData) -> [String] {
        Array(Set(currencies).intersection(data.missingRates)).sorted()
    }

    // MARK: Compare

    struct Comparison: Equatable {
        let current: Int
        let previous: Int
        /// Whole percent against the previous span; nil when the previous span had no spending.
        let changePercent: Int?
        let currentRange: AskRange
        let previousRange: AskRange
        let currentPeriod: AskPeriod
        let previousPeriod: AskPeriod
    }

    /// Spending in a month against the month before. The running month is compared with the same days of last month,
    /// so a half-finished month is not set against a whole one. Other periods compare the month they fall in.
    static func compare(_ period: AskPeriod, category: String? = nil, merchant: String? = nil, _ data: AskData) -> Comparison? {
        let today = parts(data.now, data.calendar)
        var year = today.year
        var month = today.month
        if case .lastMonth = period { let p = previousMonth(year: year, month: month); year = p.year; month = p.month }
        if case .month(let y, let m) = period { year = y; month = m }
        let running = year == today.year && month == today.month
        let prior = previousMonth(year: year, month: month)
        guard let current = monthRange(year: year, month: month, through: running ? today.day : nil, calendar: data.calendar),
              let before = monthRange(year: prior.year, month: prior.month, through: running ? today.day : nil, calendar: data.calendar) else { return nil }
        let names = categoryNames(category)
        let now = netSpentCents(rows(data, current, category: category, merchant: merchant), data, in: names)
        let then = netSpentCents(rows(data, before, category: category, merchant: merchant), data, in: names)
        let change: Int? = then > 0 ? Aggregates.spendingChange(spent: Double(now), previous: Double(then)) : nil
        return Comparison(current: now, previous: then, changePercent: change, currentRange: current, previousRange: before,
                          currentPeriod: .month(year: year, month: month), previousPeriod: .month(year: prior.year, month: prior.month))
    }

    // MARK: Budget

    struct BudgetLineStatus: Equatable {
        let category: String
        let plannedCents: Int
        let spentCents: Int
        var leftCents: Int { plannedCents - spentCents }
    }

    /// This month's plan against spending, for every planned line or only the one that covers `category`. nil when nothing is planned.
    static func budget(category: String? = nil, _ data: AskData) -> [BudgetLineStatus]? {
        guard let month = range(.thisMonth, now: data.now, calendar: data.calendar) else { return nil }
        var out: [BudgetLineStatus] = []
        for row in data.budgets where row.plannedCents > 0 {
            if let category, row.category != category, !Catalog.budgetCategories(for: row.category).contains(category) { continue }
            let names = Set(Catalog.budgetCategories(for: row.category))
            let spent = spentCents(rows(data, month).filter { touches($0, names) }, data, in: names)
            out.append(BudgetLineStatus(category: row.category, plannedCents: row.plannedCents, spentCents: spent))
        }
        return out.isEmpty ? nil : out
    }

    // MARK: Balances

    static func accountsCents(_ data: AskData) -> Int {
        data.accounts.reduce(0) { $0 + Cents.clamped(data.convert(Double($1.balanceCents), $1.currency)) }
    }

    static func debtsCents(_ data: AskData) -> Int {
        data.debts.reduce(0) { $0 + Cents.clamped(data.convert(Double($1.currentCents), $1.currency)) }
    }

    static func debtMinimumsCents(_ data: AskData) -> Int {
        data.debts.filter { $0.currentCents > 0 }.reduce(0) { $0 + Cents.clamped(data.convert(Double($1.minimumCents), $1.currency)) }
    }

    static func netWorthCents(_ data: AskData) -> Int { accountsCents(data) + data.assetsCents - debtsCents(data) }

    /// Safe to spend this month and what that allows per remaining day, today included. Never a negative daily figure.
    static func safeToSpend(_ data: AskData) -> (monthCents: Int, perDayCents: Int, daysLeft: Int)? {
        guard let safe = data.safe else { return nil }
        let t = parts(data.now, data.calendar)
        let left = max(daysInMonth(year: t.year, month: t.month, calendar: data.calendar) - t.day + 1, 1)
        return (safe.safeCents, max(safe.safeCents, 0) / left, left)
    }

    struct GoalStatus: Equatable {
        let name: String
        let savedCents: Int
        let targetCents: Int
        var percent: Int { targetCents > 0 ? min(100, Int((Double(savedCents) / Double(targetCents) * 100).rounded(.down))) : 0 }
        var leftCents: Int { max(0, targetCents - savedCents) }
    }

    static func goals(_ data: AskData) -> [GoalStatus] {
        data.goals.map { goal in
            GoalStatus(name: goal.name,
                       savedCents: Cents.clamped(data.convert(Double(goal.currentCents), goal.currency)),
                       targetCents: Cents.clamped(data.convert(Double(goal.targetCents), goal.currency)))
        }
    }
}
