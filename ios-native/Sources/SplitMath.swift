import Foundation

/// Pure helpers for dividing one transaction across categories. Everything is whole cents; Double is only the stored form.
enum SplitMath {
    static let maxParts = 12

    /// True when there are 2 to `maxParts` parts, each above zero, adding up exactly to the total.
    static func validate(totalCents: Int, parts: [Int]) -> Bool {
        totalCents > 0 && (2...maxParts).contains(parts.count) && parts.allSatisfy { $0 > 0 } && parts.reduce(0, +) == totalCents
    }

    /// What is still to assign: positive when parts fall short, negative when they pass the total.
    static func remaining(totalCents: Int, parts: [Int]) -> Int { totalCents - parts.reduce(0, +) }

    /// Equal parts that add up exactly; the leftover cents go one each to the first parts.
    static func evenSplit(totalCents: Int, ways: Int) -> [Int] {
        guard ways > 0, totalCents >= 0 else { return [] }
        let base = totalCents / ways, extra = totalCents % ways
        return (0..<ways).map { base + ($0 < extra ? 1 : 0) }
    }

    /// Cents typed in a field, nil when empty or not a number.
    static func cents(fromText text: String) -> Int? { typedAmount(text).map { Cents.from($0) } }

    /// Stored form: the existing Split with a Double amount, so old data and the database column keep working.
    static func splits(categories: [String], cents: [Int]) -> [Split] {
        zip(categories, cents).map { Split(category: $0, amount: Double($1) / 100) }
    }
}

extension Store {
    /// Index of the same row the older edit paths find.
    func rowIndex(of tx: Tx) -> Int? {
        transactions.firstIndex(where: { ($0.id ?? "x") == (tx.id ?? "x") && $0.merchant == tx.merchant && $0.occurredOn == tx.occurredOn })
    }

    /// Divides a saved transaction. An empty list removes the division. Parts must add up to the total to the cent.
    @discardableResult func setSplits(_ tx: Tx, to splits: [Split]) async -> Bool {
        guard let index = rowIndex(of: tx) else { return false }
        if !splits.isEmpty {
            guard SplitMath.validate(totalCents: abs(transactions[index].amountCents), parts: splits.map { Cents.from($0.amount) }) else { return false }
        }
        transactions[index].splits = splits.isEmpty ? nil : splits
        if let id = tx.id { await queue("PATCH", "/rest/v1/transactions?id=eq.\(id)", ["splits": splits.map { ["category": $0.category, "amount": $0.amount] }]) }
        return true
    }
}
