import Foundation

/// Equal-split balances for a shared space and the fewest payments that clear them.
enum SettleUp {
    struct Payment: Equatable { let from: String; let to: String; let cents: Int }

    /// Positive: the person is owed money. Negative: they owe. Sums to zero.
    /// Everyone who paid counts as a participant, even after leaving, so the books always close.
    /// A leftover cent goes to the lowest ids, so the result never depends on array order.
    static func balances(paid: [(user: String, cents: Int)], members: [String]) -> [String: Int] {
        var paidBy: [String: Int] = [:]
        for item in paid { paidBy[item.user, default: 0] += item.cents }
        let people = Set(members).union(paidBy.keys).sorted()
        guard !people.isEmpty else { return [:] }
        let total = paidBy.values.reduce(0, +)
        let base = total / people.count, extra = total % people.count
        var result: [String: Int] = [:]
        for (i, person) in people.enumerated() { result[person] = paidBy[person, default: 0] - (base + (i < extra ? 1 : 0)) }
        return result
    }

    /// Largest debtor pays the largest creditor until everyone is even.
    static func payments(_ balances: [String: Int]) -> [Payment] {
        var owes = balances.filter { $0.value < 0 }.map { ($0.key, -$0.value) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        var owed = balances.filter { $0.value > 0 }.map { ($0.key, $0.value) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        var out: [Payment] = []
        while let debtor = owes.first, let creditor = owed.first {
            let amount = min(debtor.1, creditor.1)
            out.append(Payment(from: debtor.0, to: creditor.0, cents: amount))
            owes[0].1 -= amount; owed[0].1 -= amount
            if owes[0].1 == 0 { owes.removeFirst() }
            if owed[0].1 == 0 { owed.removeFirst() }
        }
        return out
    }
}
