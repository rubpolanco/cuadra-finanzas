import Foundation

/// New rule columns (match kind, amount range, type, priority) reach Supabase only when this is on and
/// docs/migrations/2027-01-rule-conditions.sql has been run. Until then they live on this phone only, and the payload omits the keys.
enum RuleConditions {
    static let enabled = false
    static let keys = ["match_kind", "min_cents", "max_cents", "applies_to", "priority"]
}

/// Picks the rule for a merchant and amount. Pure and deterministic: higher priority first, and rules with
/// the same priority (all of them in old data) keep the order they are stored in, as rules.first(where:) always did.
enum RuleEngine {
    struct Match: Equatable { let rule: TxRule; let reason: String }
    struct Change { let tx: Tx; let newCategory: String; let rule: TxRule }

    /// A rule prepared once so thousands of rows can be tested without lowercasing the rule again.
    struct Compiled {
        let rule: TxRule
        let kind: String
        let terms: [String]
    }

    static func terms(of rule: TxRule) -> [String] {
        if rule.matchKind == "containsAny" {
            return rule.merchantContains.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return [rule.merchantContains.lowercased()]
    }

    /// Rules in the order they are tried.
    static func compile(_ rules: [TxRule]) -> [Compiled] {
        rules.enumerated()
            .sorted { a, b in
                let pa = a.element.priority ?? 0, pb = b.element.priority ?? 0
                return pa != pb ? pa > pb : a.offset < b.offset
            }
            .map { Compiled(rule: $0.element, kind: $0.element.matchKind ?? "contains", terms: terms(of: $0.element)) }
    }

    /// The matched term when the rule fits, else nil. `lowerMerchant` is already lowercased.
    static func matchedTerm(_ compiled: Compiled, lowerMerchant: String, cents: Int) -> String? {
        let rule = compiled.rule
        switch rule.appliesTo {
        case "expense": guard cents <= 0 else { return nil }
        case "income": guard cents > 0 else { return nil }
        default: break
        }
        let size = abs(cents)
        if let low = rule.minCents, size < low { return nil }
        if let high = rule.maxCents, size > high { return nil }
        if compiled.kind == "startsWith" { return compiled.terms.first { lowerMerchant.hasPrefix($0) } }
        return compiled.terms.first { lowerMerchant.contains($0) }
    }

    /// `account` is accepted for callers that have it; a rule's account is what a match assigns, not a condition.
    static func firstMatch(merchant: String, cents: Int, account: String, rules: [TxRule]) -> Match? {
        let lower = merchant.lowercased()
        for compiled in compile(rules) {
            if let term = matchedTerm(compiled, lowerMerchant: lower, cents: cents) { return Match(rule: compiled.rule, reason: term) }
        }
        return nil
    }

    /// What applying the rules to existing rows would change: only rows whose category differs, never divided rows,
    /// never rows in `skipping` (categories the user set by hand). Rules are prepared once and each merchant is lowercased once.
    static func preview(rules: [TxRule], over txs: [Tx], skipping: Set<String> = []) -> [Change] {
        let ordered = compile(rules)
        guard !ordered.isEmpty else { return [] }
        var changes: [Change] = []
        for tx in txs {
            guard let id = tx.id, !skipping.contains(id), tx.splits?.isEmpty != false else { continue }
            let lower = tx.merchant.lowercased()
            for compiled in ordered where matchedTerm(compiled, lowerMerchant: lower, cents: tx.amountCents) != nil {
                if compiled.rule.category != tx.category { changes.append(Change(tx: tx, newCategory: compiled.rule.category, rule: compiled.rule)) }
                break
            }
        }
        return changes
    }

    private static func overlap(_ a: TxRule, _ b: TxRule) -> Bool {
        let kinds = [a.appliesTo ?? "any", b.appliesTo ?? "any"]
        if kinds[0] != "any", kinds[1] != "any", kinds[0] != kinds[1] { return false }
        let low = max(a.minCents ?? 0, b.minCents ?? 0)
        let high = min(a.maxCents ?? Int.max, b.maxCents ?? Int.max)
        return low <= high
    }

    /// Pairs of rules with the same text and kind that could both match one row but give different categories.
    /// In each pair the first is the one that wins.
    static func conflicts(_ rules: [TxRule]) -> [(TxRule, TxRule)] {
        var groups: [String: [TxRule]] = [:]
        var order: [String] = []
        for compiled in compile(rules) {
            let key = compiled.kind + "|" + compiled.terms.sorted().joined(separator: ",")
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(compiled.rule)
        }
        var out: [(TxRule, TxRule)] = []
        for key in order {
            let group = groups[key] ?? []
            for i in group.indices { for j in group.indices where j > i && group[i].category != group[j].category && overlap(group[i], group[j]) { out.append((group[i], group[j])) } }
        }
        return out
    }

    /// Row sent to Supabase. The new columns are left out while RuleConditions.enabled is false.
    static func payload(_ rule: TxRule, uid: String, enabled: Bool = RuleConditions.enabled) -> [String: Any] {
        var body: [String: Any] = ["id": rule.id ?? UUID().uuidString, "user_id": uid, "merchant_contains": rule.merchantContains, "category": rule.category, "tags": rule.tags ?? []]
        if let account = rule.accountName { body["account_name"] = account } else { body["account_name"] = NSNull() }
        if enabled {
            body["match_kind"] = rule.matchKind ?? NSNull()
            body["min_cents"] = rule.minCents ?? NSNull()
            body["max_cents"] = rule.maxCents ?? NSNull()
            body["applies_to"] = rule.appliesTo ?? NSNull()
            body["priority"] = rule.priority ?? NSNull()
        }
        return body
    }

    /// Keeps the new columns of local rules the server cannot hold yet, so a download does not wipe them.
    static func keepingLocalConditions(server: [TxRule], local: [TxRule], enabled: Bool = RuleConditions.enabled) -> [TxRule] {
        guard !enabled else { return server }
        let byId = Dictionary(local.compactMap { rule in rule.id.map { ($0, rule) } }, uniquingKeysWith: { first, _ in first })
        return server.map { rule in
            guard let id = rule.id, let mine = byId[id] else { return rule }
            var merged = rule
            merged.matchKind = mine.matchKind; merged.minCents = mine.minCents; merged.maxCents = mine.maxCents; merged.appliesTo = mine.appliesTo; merged.priority = mine.priority
            return merged
        }
    }
}
