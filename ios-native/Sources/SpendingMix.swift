import Foundation

/// Display-only splits of a month's spending by category. No store and nothing saved, so the numbers can be tested.
enum SpendingMix {
    struct Segment: Equatable {
        let name: String
        let amount: Double
        /// 0...1 of the month's spending.
        let share: Double
        /// True for the rolled-up remainder after the top categories.
        let isOther: Bool
    }

    struct Mover: Equatable {
        let name: String
        let current: Double
        let previous: Double
        /// Whole percent against last month; nil when last month had no spending in the category ("Nuevo").
        let change: Int?
        var delta: Double { current - previous }
    }

    private static func byCategory(_ transactions: [Tx], monthPrefix: String, convert: Aggregates.Convert) -> [(name: String, value: Double)] {
        let inMonth: [Tx] = transactions.filter { $0.occurredOn.hasPrefix(monthPrefix) }
        return Aggregates.spentByCategory(inMonth, convert: convert)
    }

    /// The `top` largest categories of the month plus one rolled-up remainder, largest first. Empty with no spending.
    static func split(_ transactions: [Tx], monthPrefix: String, top: Int = 4, convert: Aggregates.Convert) -> [Segment] {
        let ranked = byCategory(transactions, monthPrefix: monthPrefix, convert: convert)
        var total = 0.0
        for item in ranked { total += item.value }
        guard total > 0 else { return [] }
        var out: [Segment] = []
        var rest = 0.0
        for (index, item) in ranked.enumerated() {
            if index < top { out.append(Segment(name: item.name, amount: item.value, share: item.value / total, isOther: false)) } else { rest += item.value }
        }
        if rest > 0 { out.append(Segment(name: "Otros gastos agrupados", amount: rest, share: rest / total, isOther: true)) }
        return out
    }

    /// Categories whose spending moved the most against the month before, biggest absolute change first.
    static func movers(_ transactions: [Tx], month: String, previous: String, count: Int = 3, convert: Aggregates.Convert) -> [Mover] {
        var now: [String: Double] = [:]
        var before: [String: Double] = [:]
        for item in byCategory(transactions, monthPrefix: month, convert: convert) { now[item.name] = item.value }
        for item in byCategory(transactions, monthPrefix: previous, convert: convert) { before[item.name] = item.value }
        var all: [Mover] = []
        for name in Set(now.keys).union(before.keys) {
            let current = now[name] ?? 0
            let last = before[name] ?? 0
            if abs(current - last) <= 0.005 { continue }
            all.append(Mover(name: name, current: current, previous: last, change: Aggregates.spendingChange(spent: current, previous: last)))
        }
        all.sort { (a: Mover, b: Mover) -> Bool in
            let x = abs(a.delta), y = abs(b.delta)
            return x != y ? x > y : a.name < b.name
        }
        return Array(all.prefix(count))
    }
}
