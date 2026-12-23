import Foundation

/// What the user changed by hand, kept on this phone only (corrections-<uid>.json). Feeds the learner and tells
/// retro-apply which categories not to touch.
struct CorrectionLog: Codable, Equatable {
    struct Entry: Codable, Equatable {
        var merchant: String
        var from: String
        var to: String
        var at: String
        var txId: String?
    }
    static let maxEntries = 500
    static let maxEdited = 5000

    var entries: [Entry] = []
    /// Ids of transactions whose category the user chose by hand. Retro-apply never overrides these.
    var editedIds: [String] = []

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entries = try c.decodeIfPresent([Entry].self, forKey: .entries) ?? []
        editedIds = try c.decodeIfPresent([String].self, forKey: .editedIds) ?? []
    }
    enum CodingKeys: String, CodingKey { case entries, editedIds }

    var isEmpty: Bool { entries.isEmpty && editedIds.isEmpty }

    static func key(_ merchant: String) -> String {
        merchant.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    mutating func record(merchant: String, from: String, to: String, txId: String?, at: String) {
        guard from != to else { return }
        entries.append(Entry(merchant: merchant, from: from, to: to, at: at, txId: txId))
        if entries.count > Self.maxEntries { entries.removeFirst(entries.count - Self.maxEntries) }
        if let txId { markEdited([txId]) }
    }

    mutating func markEdited(_ ids: [String]) {
        var seen = Set(editedIds)
        for id in ids where seen.insert(id).inserted { editedIds.append(id) }
        if editedIds.count > Self.maxEdited { editedIds.removeFirst(editedIds.count - Self.maxEdited) }
    }

    mutating func removeEdited(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        editedIds.removeAll { ids.contains($0) }
    }

    /// Times this merchant was moved to `category`.
    func count(merchant: String, to category: String) -> Int {
        let wanted = Self.key(merchant)
        return entries.reduce(0) { $0 + ($1.to == category && Self.key($1.merchant) == wanted ? 1 : 0) }
    }

    /// Union for restores: the same correction is not added twice.
    mutating func merge(_ other: CorrectionLog) {
        // Only the newest `maxEntries` can survive, so a huge file is cut first instead of compared row by row.
        for entry in other.entries.suffix(Self.maxEntries) where !entries.contains(entry) { entries.append(entry) }
        if entries.count > Self.maxEntries { entries.removeFirst(entries.count - Self.maxEntries) }
        markEdited(other.editedIds)
    }
}

extension Persistence {
    @discardableResult
    static func saveCorrections(_ log: CorrectionLog, uid: String) -> Bool {
        guard let url = fileURL("corrections-\(uid)") else { return false }
        if log.isEmpty { try? FileManager.default.removeItem(at: url); return true }
        do { try JSONEncoder().encode(log).write(to: url, options: [.atomic, .completeFileProtection]); return true }
        catch { Diagnostics.shared.record("persist_failed", ["file": "corrections", "error": String(describing: type(of: error))]); return false }
    }
    static func loadCorrections(uid: String) -> CorrectionLog? { load(CorrectionLog.self, name: "corrections-\(uid)") }
}
