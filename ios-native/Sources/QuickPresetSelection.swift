import Foundation

/// Picks the expenses worth a one-tap widget button.
enum QuickPresets {
    /// Base currency expenses of the last 60 days that repeat (same merchant, amount and category at least twice),
    /// most frequent first, ties broken by most recent then merchant.
    static func select(_ transactions: [Tx], now: Date, limit: Int = 3, calendar: Calendar = .current) -> [QuickPreset] {
        let cutoff = WeekReview.day(now, -60, calendar)
        struct Group { var count = 0; var latest = ""; var merchant = ""; var cents = 0; var category = "" }
        var groups: [String: Group] = [:]
        for tx in transactions where tx.amountCents < 0 && tx.currency == Money.base {
            let day = String(tx.occurredOn.prefix(10))
            guard day >= cutoff else { continue }
            let key = "\(tx.merchant.lowercased())|\(tx.amountCents)|\(tx.category)"
            var g = groups[key] ?? Group(count: 0, latest: "", merchant: tx.merchant, cents: -tx.amountCents, category: tx.category)
            g.count += 1
            if day >= g.latest { g.latest = day; g.merchant = tx.merchant }
            groups[key] = g
        }
        let ranked = groups.values.filter { $0.count >= 2 }.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            if $0.latest != $1.latest { return $0.latest > $1.latest }
            return $0.merchant < $1.merchant
        }
        return ranked.prefix(limit).map { QuickPreset(merchant: $0.merchant, cents: $0.cents, category: $0.category, currency: Money.base) }
    }

    /// Turns what the widget logged into transactions. Skips anything already handled.
    @MainActor static func ingest(into store: Store, defaults: UserDefaults?) async {
        guard let defaults, store.isActive || store.isDemo else { return }
        let account = store.accounts.first?.name ?? "Efectivo"
        // Acknowledged one by one, after it is saved: a stop halfway leaves the rest waiting for the next time.
        var added = false
        for item in PendingExpenses.pending(defaults) {
            guard await store.addTransaction(merchant: item.merchant, signedAmount: -Double(item.cents) / 100, category: item.category, account: account, currency: item.currency, date: item.date, tags: [], roundUp: false) else { continue }
            PendingExpenses.acknowledge(item, defaults); added = true
        }
        if added { store.persist() }
    }
}
