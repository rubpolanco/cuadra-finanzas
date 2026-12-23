import Foundation

/// Request paths for writes that touch many rows. One `id=in.(a,b,c)` request replaces one request per row.
enum BulkPaths {
    static let chunk = 100

    private static func isSafe(_ id: String) -> Bool { !id.isEmpty && id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } }

    /// Repeated ids count once. At most `chunk` ids per request, in the order given. An id with unusual characters
    /// gets its own `eq.` path so it can never break the list.
    static func paths(table: String, ids: [String], chunk: Int = BulkPaths.chunk) -> [String] {
        var seen = Set<String>()
        let unique = ids.filter { seen.insert($0).inserted }
        let safe = unique.filter(isSafe), odd = unique.filter { !isSafe($0) }
        let size = max(1, chunk)
        let lists = stride(from: 0, to: safe.count, by: size).map { start in
            "/rest/v1/\(table)?id=in.(\(safe[start..<min(start + size, safe.count)].joined(separator: ",")))"
        }
        return lists + odd.map { "/rest/v1/\(table)?id=eq.\($0)" }
    }
}

extension Store {
    /// Changes many transactions at once: one local update, then one request per 100 rows for category or reviewed.
    /// Tags are added to what each row has and go up one row at a time, because each row ends with different tags.
    /// Returns the rows as they were, for Deshacer.
    @discardableResult func bulkUpdate(ids: Set<String>, category: String? = nil, addTags: [String] = [], reviewed: Bool? = nil, markEdited: Bool = true) async -> [Tx] {
        guard !ids.isEmpty, category != nil || reviewed != nil || !addTags.isEmpty else { return [] }
        var list = transactions
        var before: [Tx] = []
        var tagRows: [(id: String, tags: [String])] = []
        for index in list.indices {
            guard let id = list[index].id, ids.contains(id) else { continue }
            var row = list[index]
            if let category { row.category = category }
            if let reviewed { row.reviewed = reviewed }
            if !addTags.isEmpty {
                var tags = row.tags ?? []
                for tag in addTags where !tags.contains(tag) { tags.append(tag) }
                row.tags = tags
                if tags != (list[index].tags ?? []) { tagRows.append((id, tags)) }
            }
            guard row != list[index] else { continue }
            before.append(list[index])
            list[index] = row
        }
        guard !before.isEmpty else { return [] }
        transactions = list
        if markEdited, category != nil { markHandEdited(before.compactMap(\.id)) }
        var body: [String: Any] = [:]
        if let category { body["category"] = category }
        if let reviewed { body["reviewed"] = reviewed }
        if !body.isEmpty {
            for path in BulkPaths.paths(table: "transactions", ids: before.compactMap(\.id)) { await queue("PATCH", path, body) }
        }
        for row in tagRows { await queue("PATCH", "/rest/v1/transactions?id=eq.\(row.id)", ["tags": row.tags]) }
        return before
    }

    /// Puts rows back as `before` had them (category, reviewed, tags).
    func restoreRows(_ before: [Tx], clearHandEdited: Set<String> = []) async {
        var wanted: [String: Tx] = [:]
        for row in before { if let id = row.id { wanted[id] = row } }
        var list = transactions
        var groups: [String: (category: String, reviewed: Bool, ids: [String])] = [:]
        var tagRows: [(id: String, tags: [String])] = []
        for index in list.indices {
            guard let id = list[index].id, let old = wanted[id] else { continue }
            if list[index].tags != old.tags { tagRows.append((id, old.tags ?? [])) }
            list[index].category = old.category; list[index].reviewed = old.reviewed; list[index].tags = old.tags
            let key = "\(old.category)|\(old.reviewed)"
            var group = groups[key] ?? (old.category, old.reviewed, [])
            group.ids.append(id)
            groups[key] = group
        }
        transactions = list
        if !clearHandEdited.isEmpty {
            corrections.removeEdited(clearHandEdited)
            saveCorrections()
        }
        for key in groups.keys.sorted() {
            guard let group = groups[key] else { continue }
            for path in BulkPaths.paths(table: "transactions", ids: group.ids) { await queue("PATCH", path, ["category": group.category, "reviewed": group.reviewed]) }
        }
        for row in tagRows { await queue("PATCH", "/rest/v1/transactions?id=eq.\(row.id)", ["tags": row.tags]) }
    }

    /// Deletes many transactions, gives their amounts back to the accounts, and sends one request per 100 rows.
    @discardableResult func bulkDelete(ids: Set<String>) async -> Int {
        let doomed = transactions.filter { $0.id.map(ids.contains) ?? false }
        guard !doomed.isEmpty else { return 0 }
        transactions = transactions.filter { !($0.id.map(ids.contains) ?? false) }
        removeReceipts(txIds: ids)
        for tx in doomed { await adjustBalance(label: tx.accountName, signedCents: -tx.amountCents, currency: tx.currency) }
        for path in BulkPaths.paths(table: "transactions", ids: doomed.compactMap(\.id)) { await queue("DELETE", path) }
        return doomed.count
    }

    /// Applies a retro-apply preview, one bulk update per new category. Rules do not count as the user's own edits.
    func applyRuleChanges(_ changes: [RuleEngine.Change]) async -> [Tx] {
        var byCategory: [String: Set<String>] = [:]
        for change in changes { if let id = change.tx.id { byCategory[change.newCategory, default: []].insert(id) } }
        var before: [Tx] = []
        for category in byCategory.keys.sorted() { before += await bulkUpdate(ids: byCategory[category] ?? [], category: category, markEdited: false) }
        return before
    }
}
