import Foundation

/// On-device category suggestions learned from the user's own history. No network, no model download.
enum Learner {
    struct Suggestion: Equatable { let category: String; let confidence: Double }

    static func tokens(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .split { !$0.isLetter }
            .map(String.init)
            .filter { $0.count >= 3 }
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func top<N: Comparable>(_ counts: [String: N]) -> (name: String, value: N)? {
        counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.first.map { ($0.key, $0.value) }
    }

    /// Exact merchant match wins. Otherwise words shared with past merchants vote, and the winner needs
    /// at least two supporting past entries and 60 percent of the vote.
    static func suggest(merchant: String, income: Bool, history: [Tx]) -> Suggestion? {
        let wanted = Set(tokens(merchant))
        guard !wanted.isEmpty else { return nil }
        let key = normalized(merchant)
        var exact: [String: Int] = [:]
        var perToken: [String: [String: Int]] = [:]
        for tx in history where (tx.amountCents > 0) == income {
            let t = tokens(tx.merchant)
            if normalized(tx.merchant) == key { exact[tx.category, default: 0] += 1 }
            for token in Set(t) where wanted.contains(token) { perToken[token, default: [:]][tx.category, default: 0] += 1 }
        }
        if let best = top(exact) { return Suggestion(category: best.name, confidence: 1) }
        var score: [String: Double] = [:]
        var support = 0
        for counts in perToken.values {
            let total = counts.values.reduce(0, +)
            support += total
            for (category, n) in counts { score[category, default: 0] += Double(n) }
        }
        let sum = score.values.reduce(0, +)
        guard support >= 2, sum > 0, let best = top(score) else { return nil }
        let confidence = best.value / sum
        return confidence >= 0.6 ? Suggestion(category: best.name, confidence: confidence) : nil
    }
}
