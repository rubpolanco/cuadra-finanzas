import Foundation

/// Last known server state, so the app opens instantly and works offline.
struct Snapshot: Codable {
    var transactions: [Tx]
    var accounts: [Account]
    var debts: [Debt]
    var goals: [Goal]
    var budgets: [BudgetRow]
    var transfers: [Transfer]
    var recurring: [RecurringItem]
    var rules: [TxRule]
    var payments: [DebtPayment]?
}

/// A write that has been applied locally and still has to reach Supabase.
struct PendingOp: Codable {
    let id: String
    let method: String
    let path: String
    let body: Data?
    let upsert: Bool
}

enum Persistence {
    static func saveOutbox(_ ops: [PendingOp], uid: String) {
        guard let url = url("outbox-\(uid)") else { return }
        if ops.isEmpty { try? FileManager.default.removeItem(at: url); return }
        if let data = try? JSONEncoder().encode(ops) { try? data.write(to: url, options: [.atomic, .completeFileProtection]) }
    }
    static func loadOutbox(uid: String) -> [PendingOp] {
        guard let url = url("outbox-\(uid)"), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([PendingOp].self, from: data)) ?? []
    }
    private static func url(_ name: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(name).json")
    }
    static func save(_ snapshot: Snapshot, uid: String) {
        guard let url = url("snapshot-\(uid)") else { return }
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: [.atomic, .completeFileProtection])
        }
    }
    static func load(uid: String) -> Snapshot? {
        guard let url = url("snapshot-\(uid)"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }
    static func clear(uid: String) {
        for name in ["snapshot-\(uid)", "outbox-\(uid)"] { if let url = url(name) { try? FileManager.default.removeItem(at: url) } }
    }
}
