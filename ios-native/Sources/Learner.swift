import Foundation

/// On-device category suggestions learned from the user's own history. No network, no model download.
enum Learner {
    struct Suggestion: Equatable { let category: String; let confidence: Double }

    /// Where a guess comes from, shown on its chip.
    enum Source: String { case rule, learned, history }
    struct Guess: Equatable { let category: String; let confidence: Double; let source: Source }

    /// A correction counts as this many past entries.
    static let correctionWeight = 3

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

    private static let incomeNames: Set<String> = Set(Catalog.income.map(\.name))

    /// Votes counted once from history (and corrections), so many rows can be asked about without scanning history again.
    struct Index {
        fileprivate var exact: [String: [String: Int]] = [:]
        fileprivate var token: [String: [String: Int]] = [:]
        fileprivate var learned: Set<String> = []

        init(history: [Tx], corrections: CorrectionLog? = nil) {
            for tx in history {
                let side = tx.amountCents > 0 ? "i" : "e"
                exact[side + Learner.normalized(tx.merchant), default: [:]][tx.category, default: 0] += 1
                for word in Set(Learner.tokens(tx.merchant)) { token[side + word, default: [:]][tx.category, default: 0] += 1 }
            }
            for entry in corrections?.entries ?? [] {
                let side = Learner.incomeNames.contains(entry.to) ? "i" : "e"
                let key = side + Learner.normalized(entry.merchant)
                exact[key, default: [:]][entry.to, default: 0] += Learner.correctionWeight
                learned.insert("x" + key + "|" + entry.to)
                for word in Set(Learner.tokens(entry.merchant)) {
                    token[side + word, default: [:]][entry.to, default: 0] += Learner.correctionWeight
                    learned.insert("t" + side + word + "|" + entry.to)
                }
            }
        }
    }

    private struct Votes {
        var exact: [String: Int] = [:]
        var score: [String: Int] = [:]
        var support = 0
        var learned: Set<String> = []
    }

    private static func votes(_ index: Index, merchant: String, income: Bool) -> Votes? {
        let wanted = Set(tokens(merchant))
        guard !wanted.isEmpty else { return nil }
        let side = income ? "i" : "e"
        let key = side + normalized(merchant)
        var out = Votes()
        out.exact = index.exact[key] ?? [:]
        for category in out.exact.keys where index.learned.contains("x" + key + "|" + category) { out.learned.insert(category) }
        for word in wanted {
            guard let counts = index.token[side + word] else { continue }
            out.support += counts.values.reduce(0, +)
            for (category, n) in counts {
                out.score[category, default: 0] += n
                if index.learned.contains("t" + side + word + "|" + category) { out.learned.insert(category) }
            }
        }
        return out
    }

    /// Exact merchant match wins. Otherwise words shared with past merchants vote, and the winner needs
    /// at least two supporting past entries and 60 percent of the vote.
    static func suggest(merchant: String, income: Bool, history: [Tx], corrections: CorrectionLog? = nil) -> Suggestion? {
        suggest(index: Index(history: history, corrections: corrections), merchant: merchant, income: income)
    }

    static func suggest(index: Index, merchant: String, income: Bool) -> Suggestion? {
        guard let v = votes(index, merchant: merchant, income: income) else { return nil }
        if let best = top(v.exact) { return Suggestion(category: best.name, confidence: 1) }
        let sum = Double(v.score.values.reduce(0, +))
        guard v.support >= 2, sum > 0, let best = top(v.score) else { return nil }
        let confidence = Double(best.value) / sum
        return confidence >= 0.6 ? Suggestion(category: best.name, confidence: confidence) : nil
    }

    /// Up to `limit` guesses, best first: a matching rule, then what corrections and history say.
    static func suggestTop(merchant: String, income: Bool, history: [Tx], corrections: CorrectionLog? = nil, rules: [TxRule] = [], limit: Int = 2) -> [Guess] {
        suggestTop(index: Index(history: history, corrections: corrections), merchant: merchant, income: income, rules: rules, limit: limit)
    }

    static func suggestTop(index: Index, merchant: String, income: Bool, rules: [TxRule] = [], limit: Int = 2) -> [Guess] {
        var out: [Guess] = []
        func add(_ guess: Guess) { if out.count < limit, !out.contains(where: { $0.category == guess.category }) { out.append(guess) } }
        if let match = RuleEngine.firstMatch(merchant: merchant, cents: income ? 1 : -1, account: "", rules: rules) {
            add(Guess(category: match.rule.category, confidence: 1, source: .rule))
        }
        guard let v = votes(index, merchant: merchant, income: income) else { return out }
        func source(_ category: String) -> Source { v.learned.contains(category) ? .learned : .history }
        if !v.exact.isEmpty {
            let total = Double(v.exact.values.reduce(0, +))
            for (position, item) in v.exact.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }).enumerated() {
                add(Guess(category: item.key, confidence: position == 0 ? 1 : Double(item.value) / total, source: source(item.key)))
            }
        } else if v.support >= 2 {
            let sum = Double(v.score.values.reduce(0, +))
            for (position, item) in v.score.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }).enumerated() {
                let confidence = Double(item.value) / sum
                if confidence >= (position == 0 ? 0.6 : 0.2) { add(Guess(category: item.key, confidence: confidence, source: source(item.key))) }
            }
        }
        return out
    }

    /// The text for a new rule when the user moved this merchant to `category` at least twice and no rule gives that category yet.
    static func ruleOffer(merchant: String, category: String, corrections: CorrectionLog, rules: [TxRule]) -> String? {
        let text = merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard text.count >= 2, corrections.count(merchant: merchant, to: category) >= 2 else { return nil }
        if RuleEngine.firstMatch(merchant: merchant, cents: -1, account: "", rules: rules)?.rule.category == category { return nil }
        return text
    }
}
