import Foundation

extension Store {
    // MARK: Corrections (local only)

    func reloadCorrections() { corrections = activeUid.flatMap { Persistence.loadCorrections(uid: $0) } ?? CorrectionLog() }

    // Shared with the bulk restore path so local correction cleanup is persisted.
    func saveCorrections() {
        guard !isDemo, let uid = activeUid else { return }
        if !Persistence.saveCorrections(corrections, uid: uid) { storageFailed = true }
    }

    /// The user moved `tx` to another category by hand.
    func recordCorrection(of tx: Tx, to category: String) {
        corrections.record(merchant: tx.merchant, from: tx.category, to: category, txId: tx.id, at: todayString())
        saveCorrections()
        offerRuleIfRepeated(for: tx, category: category)
    }

    func markHandEdited(_ ids: [String]) {
        corrections.markEdited(ids)
        saveCorrections()
    }

    func mergeCorrections(_ incoming: CorrectionLog) {
        corrections.merge(incoming)
        saveCorrections()
    }

    // MARK: Rule order

    /// The first id gets the highest priority. Priorities reach Supabase only when RuleConditions.enabled.
    func setRuleOrder(_ orderedIds: [String]) async {
        var priority: [String: Int] = [:]
        for (index, id) in orderedIds.enumerated() { priority[id] = orderedIds.count - index }
        for index in rules.indices { if let id = rules[index].id, let value = priority[id] { rules[index].priority = value } }
        guard RuleConditions.enabled, !isDemo, activeUid != nil else { return }
        for id in orderedIds { if let value = priority[id] { await queue("PATCH", "/rest/v1/transaction_rules?id=eq.\(id)", ["priority": value]) } }
    }

    func moveRule(_ rule: TxRule, by step: Int) async {
        var ids = RuleEngine.compile(rules).compactMap(\.rule.id)
        guard let from = ids.firstIndex(of: rule.id ?? ""), (0..<ids.count).contains(from + step) else { return }
        ids.swapAt(from, from + step)
        await setRuleOrder(ids)
    }
}

/// Offer to turn repeated corrections into a rule.
struct RuleOffer: Equatable {
    let merchant: String
    let category: String
}

extension Store {
    func offerRuleIfRepeated(for tx: Tx, category: String) {
        if let text = Learner.ruleOffer(merchant: tx.merchant, category: category, corrections: corrections, rules: rules) {
            ruleOffer = RuleOffer(merchant: text, category: category)
        }
    }

    func acceptRuleOffer() async {
        guard let offer = ruleOffer else { return }
        ruleOffer = nil
        await addRule(merchant: offer.merchant, category: offer.category, account: "", tags: [])
    }

    /// A chip in the inbox or a sheet: set the category by hand and mark the row reviewed.
    func confirmGuess(_ tx: Tx, category: String) async {
        guard let id = tx.id else { return }
        if tx.category != category { recordCorrection(of: tx, to: category) }
        await bulkUpdate(ids: [id], category: category, reviewed: true, markEdited: false)
    }
}
