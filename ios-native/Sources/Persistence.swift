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
    /// Last month's plan, so rollover uses what was really planned then. nil in files written before this existed.
    var lastBudgets: [BudgetRow]? = nil
    /// nil means a file written before versioning existed (treated as version 1).
    var version: Int? = nil
    /// Lent and owed rows kept on this phone. nil while that feature is off and in older files.
    var loans: [Loan]? = nil
    var loanRepayments: [LoanRepayment]? = nil
}

/// A write the server refused. It stays on the device, with the server's reason, until the user retries or discards it.
struct RejectedOp: Codable, Identifiable {
    let op: PendingOp
    let reason: String
    var id: String { op.id }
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
    static let snapshotVersion = 1

    /// Writes the outbox. Returns false when the file could not be written, so callers can tell pending writes are not durable.
    @discardableResult
    static func saveOutbox(_ ops: [PendingOp], uid: String) -> Bool {
        guard let url = fileURL("outbox-\(uid)") else { return false }
        if ops.isEmpty { try? FileManager.default.removeItem(at: url); return true }
        do {
            try JSONEncoder().encode(ops).write(to: url, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            Diagnostics.shared.record("persist_failed", ["file": "outbox", "error": String(describing: type(of: error))])
            return false
        }
    }
    static func loadOutbox(uid: String) -> [PendingOp] {
        load([PendingOp].self, name: "outbox-\(uid)") ?? []
    }
    @discardableResult
    static func saveRejected(_ items: [RejectedOp], uid: String) -> Bool {
        guard let url = fileURL("rejected-\(uid)") else { return false }
        if items.isEmpty { try? FileManager.default.removeItem(at: url); return true }
        do { try JSONEncoder().encode(items).write(to: url, options: [.atomic, .completeFileProtection]); return true }
        catch { Diagnostics.shared.record("persist_failed", ["file": "rejected", "error": String(describing: type(of: error))]); return false }
    }
    static func loadRejected(uid: String) -> [RejectedOp] {
        load([RejectedOp].self, name: "rejected-\(uid)") ?? []
    }
    static func fileURL(_ name: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(name).json")
    }

    /// Synchronous write, used by the background save and by tests.
    static func saveNow(_ snapshot: Snapshot, uid: String) throws {
        guard let url = fileURL("snapshot-\(uid)") else { throw CocoaError(.fileNoSuchFile) }
        var stamped = snapshot
        stamped.version = snapshotVersion
        try JSONEncoder().encode(stamped).write(to: url, options: [.atomic, .completeFileProtection])
    }
    private static let writeLock = NSLock()
    private static var issued = 0
    private static var written: [String: Int] = [:]

    static func save(_ snapshot: Snapshot, uid: String) {
        writeLock.lock(); issued += 1; let sequence = issued; writeLock.unlock()
        Task.detached(priority: .utility) {
            do { try write(snapshot, uid: uid, sequence: sequence) }
            catch { Diagnostics.shared.record("persist_failed", ["file": "snapshot", "error": String(describing: type(of: error))]) }
        }
    }

    /// Writes one snapshot unless a newer one for the same user already reached disk, so background
    /// writes that finish out of order cannot put old data back. Returns false when skipped.
    @discardableResult
    static func write(_ snapshot: Snapshot, uid: String, sequence: Int) throws -> Bool {
        writeLock.lock(); defer { writeLock.unlock() }
        if let last = written[uid], sequence < last { return false }
        try saveNow(snapshot, uid: uid)
        written[uid] = sequence
        return true
    }
    static func load(uid: String) -> Snapshot? {
        load(Snapshot.self, name: "snapshot-\(uid)")
    }

    /// A file that exists but cannot be decoded is moved aside, never overwritten, so it can still be recovered.
    static func load<T: Decodable>(_ type: T.Type, name: String) -> T? {
        guard let url = fileURL(name), let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(T.self, from: data) { return value }
        let stamp = Int(Date().timeIntervalSince1970)
        let aside = url.deletingLastPathComponent().appendingPathComponent("\(name).unreadable-\(stamp).json")
        try? FileManager.default.moveItem(at: url, to: aside)
        Diagnostics.shared.record("persist_unreadable", ["file": name.hasPrefix("outbox") ? "outbox" : "snapshot"])
        return nil
    }
    /// Deletes the copies of unreadable files that `load` moved aside. Sign out and erase call it: they must leave no user data behind.
    static func removeUnreadable(uid: String) {
        guard let dir = fileURL("x")?.deletingLastPathComponent() else { return }
        let prefixes = ["snapshot-\(uid).unreadable-", "outbox-\(uid).unreadable-", "rejected-\(uid).unreadable-", "networth-\(uid).unreadable-", "scopes-\(uid).unreadable-", "corrections-\(uid).unreadable-", "paycheck-\(uid).unreadable-", "unusual-\(uid).unreadable-"]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where prefixes.contains(where: { name.hasPrefix($0) }) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(name)) }
    }
    /// Removes everything kept for one user, receipt photos included.
    static func clear(uid: String, receiptsBase: URL = ReceiptStore.defaultBase) {
        ReceiptStore.wipe(uid: uid, base: receiptsBase)
        for name in ["snapshot-\(uid)", "outbox-\(uid)", "rejected-\(uid)", "networth-\(uid)", "scopes-\(uid)", "corrections-\(uid)", "paycheck-\(uid)", "unusual-\(uid)"] { if let url = fileURL(name) { try? FileManager.default.removeItem(at: url) } }
    }
}
