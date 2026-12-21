import Foundation

/// Whole-cent conversion for amounts typed by the user. Rounds instead of truncating,
/// because Double(19.99) * 100 is 1998.9999999999998.
enum Cents {
    static func from(_ amount: Double) -> Int { clamped(amount * 100) }
    /// Rounds to a whole number of cents. Int(Double) traps on NaN or values past Int.max, so typing a very long number must not crash:
    /// the result is held to about 10^13 units, small enough that thousands of rows still add up without overflow.
    static func clamped(_ cents: Double) -> Int { cents.isNaN ? 0 : Int(min(max(cents, -1e15), 1e15).rounded()) }
    /// Whole cents times a rate (base units per unit), rounded; the Int twin of Store.converted.
    static func convert(_ cents: Int, rate: Double) -> Int { clamped(Double(cents) * rate) }
}

/// Pure money aggregation behind Home, Movimientos, Reportes and Presupuesto. No UI and no store,
/// so the numbers on screen can be tested against plain transactions.
enum Aggregates {
    typealias Convert = (_ amount: Double, _ currency: String) -> Double

    struct Totals: Equatable {
        var income = 0.0
        var spent = 0.0
    }

    struct Allowance: Equatable {
        var remaining: Double
        /// What can be spent each remaining day, never negative.
        var perDay: Double
        var daysLeft: Int
        var isOver: Bool { remaining < 0 }
    }

    /// Budget left for the month spread over the days still ahead, counting today. nil when nothing is planned.
    static func allowance(planned: Double, spent: Double, today: Int, daysInMonth: Int) -> Allowance? {
        guard planned > 0, daysInMonth > 0 else { return nil }
        let daysLeft = max(daysInMonth - min(max(today, 1), daysInMonth) + 1, 1)
        let remaining = planned - spent
        return Allowance(remaining: remaining, perDay: max(remaining, 0) / Double(daysLeft), daysLeft: daysLeft)
    }

    /// Running spending total for each day of a month (index 0 is day 1), in the base currency.
    static func cumulativeSpending(monthPrefix: String, days: Int, _ transactions: [Tx], convert: Convert) -> [Double] {
        var daily = Array(repeating: 0.0, count: max(days, 0))
        for tx in transactions where tx.amount < 0 && tx.occurredOn.hasPrefix(monthPrefix) {
            guard let day = Int(tx.occurredOn.suffix(2)), day >= 1, day <= daily.count else { continue }
            daily[day - 1] += convert(abs(tx.amount), tx.currency)
        }
        var running = 0.0
        return daily.map { running += $0; return running }
    }

    /// Zero or positive amounts count as income and negative as spending, each converted to the base currency.
    /// Transfers are not transactions, so they never appear here.
    static func totals(_ transactions: [Tx], convert: Convert) -> Totals {
        var result = Totals()
        for tx in transactions {
            let value = convert(abs(tx.amount), tx.currency)
            if tx.amount >= 0 { result.income += value } else { result.spent += value }
        }
        return result
    }

    /// `monthPrefix` is "yyyy-MM", matched against the start of the ISO day string.
    static func totals(_ transactions: [Tx], monthPrefix: String, convert: Convert) -> Totals {
        totals(transactions.filter { $0.occurredOn.hasPrefix(monthPrefix) }, convert: convert)
    }

    /// Splits count by part: each part goes to its own category and the parts add up to the transaction.
    static func spentByCategory(_ transactions: [Tx], convert: Convert) -> [(name: String, value: Double)] {
        var sums: [String: Double] = [:]
        for tx in transactions where tx.amount < 0 { forEachPart(tx, convert: convert) { sums[$0, default: 0] += $1 } }
        return sorted(sums)
    }

    /// Base-currency cents of each category part of a split transaction. Every part is converted and rounded half up on its
    /// own, and the rounding remainder goes to the first part so the parts sum to the converted total.
    /// nil when there is nothing to split (no splits, or splits that do not add up, which count whole in `tx.category`).
    /// `toBase` converts whole cents of the transaction's currency.
    static func splitParts(_ tx: Tx, toBase: (Int) -> Int) -> [(category: String, cents: Int)]? {
        guard tx.splits?.isEmpty == false else { return nil }
        let raw = TxParts.parts(tx)
        guard raw.count > 1 || raw[0].category != tx.category else { return nil }
        var parts = raw.map { (category: $0.category, cents: toBase($0.cents)) }
        parts[0].cents += toBase(abs(tx.amountCents)) - parts.reduce(0) { $0 + $1.cents }
        return parts
    }

    /// One call per category part of `tx` with its converted size. Without usable splits that is the whole transaction in
    /// its own category, valued exactly as the totals value it, and nothing is allocated.
    private static func forEachPart(_ tx: Tx, convert: Convert, _ body: (String, Double) -> Void) {
        if tx.splits != nil, let parts = splitParts(tx, toBase: { Cents.from(convert(Double($0) / 100, tx.currency)) }) {
            for part in parts { body(part.category, Double(part.cents) / 100) }
        } else {
            body(tx.category, convert(abs(tx.amount), tx.currency))
        }
    }

    /// Income and spending from the parts whose category passes `matching`; a split transaction adds only its matching parts.
    static func totals(_ transactions: [Tx], matching: (String) -> Bool, convert: Convert) -> Totals {
        var result = Totals()
        for tx in transactions {
            let isIncome = tx.amount >= 0
            forEachPart(tx, convert: convert) { category, value in
                guard matching(category) else { return }
                if isIncome { result.income += value } else { result.spent += value }
            }
        }
        return result
    }

    static func spentByMerchant(_ transactions: [Tx], convert: Convert) -> [(name: String, value: Double)] {
        ranked(transactions, key: \.merchant, convert: convert)
    }

    /// Spending in any of `categories` during the month; used for budget lines that group several categories.
    static func spent(in categories: [String], monthPrefix: String, _ transactions: [Tx], convert: Convert) -> Double {
        var total = 0.0
        for tx in transactions where tx.amount < 0 && tx.occurredOn.hasPrefix(monthPrefix) {
            forEachPart(tx, convert: convert) { if categories.contains($0) { total += $1 } }
        }
        return total
    }

    /// Per "yyyy-MM" month, for the cash-flow chart.
    static func monthlyTotals(_ transactions: [Tx], convert: Convert) -> [String: Totals] {
        var result: [String: Totals] = [:]
        for tx in transactions {
            let key = String(tx.occurredOn.prefix(7))
            let value = convert(abs(tx.amount), tx.currency)
            var entry = result[key] ?? Totals()
            if tx.amount >= 0 { entry.income += value } else { entry.spent += value }
            result[key] = entry
        }
        return result
    }

    /// Share of income kept, as a whole percent (truncated toward zero); nil when there is no income.
    static func savingsRate(_ totals: Totals) -> Int? {
        totals.income > 0 ? Int((totals.income - totals.spent) / totals.income * 100) : nil
    }

    /// Change in spending against a previous period, as a rounded whole percent; nil when there was no spending before.
    static func spendingChange(spent: Double, previous: Double) -> Int? {
        previous > 0 ? Int(((spent - previous) / previous * 100).rounded()) : nil
    }

    /// Largest first; equal values are ordered by name so the result does not depend on dictionary order.
    private static func ranked(_ transactions: [Tx], key: KeyPath<Tx, String>, convert: Convert) -> [(name: String, value: Double)] {
        var sums: [String: Double] = [:]
        for tx in transactions where tx.amount < 0 { sums[tx[keyPath: key], default: 0] += convert(abs(tx.amount), tx.currency) }
        return sorted(sums)
    }

    private static func sorted(_ sums: [String: Double]) -> [(name: String, value: Double)] {
        sums.map { (name: $0.key, value: $0.value) }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.name < $1.name }
    }
}
