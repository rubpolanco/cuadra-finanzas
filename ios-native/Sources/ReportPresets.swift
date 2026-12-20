import Foundation

/// Saved reports, kept on this device in a small file (no table, no migration). Included in the backup file as an optional list.
enum ReportPresets {
    static var defaultURL: URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return base.appendingPathComponent("report-presets.json")
    }
    /// A file that does not decode reads as no presets, never as a crash.
    static func load(from url: URL? = defaultURL) -> [SavedReport] {
        guard let url, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([SavedReport].self, from: data)) ?? []
    }
    @discardableResult static func save(_ presets: [SavedReport], to url: URL? = defaultURL) -> Bool {
        guard let url else { return false }
        if presets.isEmpty { try? FileManager.default.removeItem(at: url); return true }
        guard let data = try? JSONEncoder().encode(presets) else { return false }
        return (try? data.write(to: url, options: [.atomic, .completeFileProtection])) != nil
    }
    static func clear() { save([]) }
    /// nil when there is nothing to put in a backup, so old readers and empty phones see no new field.
    static func forBackup() -> [SavedReport]? { let list = load(); return list.isEmpty ? nil : list }
    /// A restore adds the file's reports and replaces same-id ones.
    static func merge(_ incoming: [SavedReport]?, to url: URL? = defaultURL) {
        guard let incoming, !incoming.isEmpty else { return }
        save(Backup.union(load(from: url), incoming) { $0.id }, to: url)
    }
}
