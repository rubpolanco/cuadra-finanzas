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
        var delta: Double { current - previous }
        /// Whole percent against last month; nil when last month had no spending in the category ("Nuevo").
        let change: Int?
    }

    /// The `top` largest categories of the month plus one rolled-up remainder, largest first. Empty with no spending.
    static func split(_ transactions: [Tx], monthPrefix: String, top: Int = 4, convert: Aggregates.Convert) -> [Segment] {
        let ranked = Aggregates.spentByCategory(transactions.filter { $0.occurredOn.hasPrefix(monthPrefix) }, convert: convert)
        let total = ranked.reduce(0) { $0 + $1.value }
        guard total > 0 else { return [] }
        var out = ranked.prefix(top).map { Segment(name: $0.name, amount: $0.value, share: $0.value / total, isOther: false) }
        let rest = ranked.dropFirst(top).reduce(0) { $0 + $1.value }
        if rest > 0 { out.append(Segment(name: "Otros", amount: rest, share: rest / total, isOther: true)) }
        return out
    }

    /// Categories whose spending moved the most against the month before, biggest absolute change first.
    static func movers(_ transactions: [Tx], month: String, previous: String, count: Int = 3, convert: Aggregates.Convert) -> [Mover] {
        let now = Dictionary(uniqueKeysWithValues: Aggregates.spentByCategory(transactions.filter { $0.occurredOn.hasPrefix(month) }, convert: convert).map { ($0.name, $0.value) })
        let before = Dictionary(uniqueKeysWithValues: Aggregates.spentByCategory(transactions.filter { $0.occurredOn.hasPrefix(previous) }, convert: convert).map { ($0.name, $0.value) })
        return Set(now.keys).union(before.keys)
            .map { name -> Mover in
                let current = now[name] ?? 0, last = before[name] ?? 0
                return Mover(name: name, current: current, previous: last, change: Aggregates.spendingChange(spent: current, previous: last))
            }
            .filter { abs($0.delta) > 0.005 }
            .sorted { abs($0.delta) != abs($1.delta) ? abs($0.delta) > abs($1.delta) : $0.name < $1.name }
            .prefix(count).map { $0 }
    }
}
