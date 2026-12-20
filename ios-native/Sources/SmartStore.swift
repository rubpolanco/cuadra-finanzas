import Foundation

extension Store {
    // MARK: Corrections (local only)

    func reloadCorrections() { corrections = activeUid.flatMap { Persistence.loadCorrections(uid: $0) } ?? CorrectionLog() }

    private func saveCorrections() {
        guard !isDemo, let uid = activeUid else { return }
        if !Persistence.saveCorrections(corrections, uid: uid) { storageFailed = true }
    }

    /// The user moved `tx` to another category by hand.
    func recordCorrection(of tx: Tx, to category: String) {
        corrections.record(merchant: tx.merchant, from: tx.category, to: category, txId: tx.id, at: todayString())
        saveCorrections()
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
