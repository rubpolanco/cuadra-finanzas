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
}

enum Persistence {
    private static func url(_ uid: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("snapshot-\(uid).json")
    }
    static func save(_ snapshot: Snapshot, uid: String) {
        guard let url = url(uid) else { return }
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: [.atomic, .completeFileProtection])
        }
    }
    static func load(uid: String) -> Snapshot? {
        guard let url = url(uid), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }
    static func clear(uid: String) {
        if let url = url(uid) { try? FileManager.default.removeItem(at: url) }
    }
}
