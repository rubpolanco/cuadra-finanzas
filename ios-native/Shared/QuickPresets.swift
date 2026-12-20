import Foundation

/// A frequent expense the widget can log with one tap. Cents are positive and in the base currency.
struct QuickPreset: Codable, Equatable, Hashable {
    var merchant: String
    var cents: Int
    var category: String
    var currency: String
}

/// An expense the widget logged. The app turns it into a transaction the next time it is active.
struct PendingExpense: Codable, Equatable {
    var id: String
    var merchant: String
    var cents: Int
    var category: String
    var currency: String
    var date: String
    /// When the widget logged it (seconds since 1970), so older ones are added first. Absent in entries written before it existed.
    var at: Double? = nil
}

/// The hand-off in the shared App Group defaults. Each expense lives under its own key, so the widget only ever
/// writes a new key and the app only ever removes one: neither reads and rewrites a shared list.
enum PendingExpenses {
    /// The old single list. Still read once, and moved to one key per expense.
    static let key = "pendingPresetExpenses"
    static let entryPrefix = "pendingPresetExpense."
    static let handledKey = "handledPresetExpenses"

    static func append(_ expense: PendingExpense, to defaults: UserDefaults) {
        var entry = expense
        if entry.at == nil { entry.at = Date().timeIntervalSince1970 }
        if let data = try? JSONEncoder().encode(entry) { defaults.set(data, forKey: entryPrefix + entry.id) }
    }

    /// What is waiting, oldest first, without removing anything: call `acknowledge` once each one is saved.
    /// An id handled before is skipped, so a repeat never becomes a second expense.
    static func pending(_ defaults: UserDefaults) -> [PendingExpense] {
        migrateLegacyList(defaults)
        let handled = Set(defaults.stringArray(forKey: handledKey) ?? [])
        var out: [PendingExpense] = []
        for name in defaults.dictionaryRepresentation().keys where name.hasPrefix(entryPrefix) {
            guard let data = defaults.data(forKey: name), let item = try? JSONDecoder().decode(PendingExpense.self, from: data), item.cents > 0, !handled.contains(item.id) else {
                defaults.removeObject(forKey: name)
                continue
            }
            out.append(item)
        }
        return out.sorted { ($0.at ?? 0, $0.id) < ($1.at ?? 0, $1.id) }
    }

    /// Marks one expense as handled and removes it. Remembered first, so a stop between the two steps cannot add it twice.
    static func acknowledge(_ item: PendingExpense, _ defaults: UserDefaults) {
        var handled = defaults.stringArray(forKey: handledKey) ?? []
        if !handled.contains(item.id) { handled.append(item.id) }
        defaults.set(Array(handled.suffix(200)), forKey: handledKey)
        defaults.removeObject(forKey: entryPrefix + item.id)
    }

    /// Everything waiting, acknowledged at once. The app uses `pending` and `acknowledge` per item instead.
    static func drain(_ defaults: UserDefaults) -> [PendingExpense] {
        let items = pending(defaults)
        items.forEach { acknowledge($0, defaults) }
        return items
    }

    private static func migrateLegacyList(_ defaults: UserDefaults) {
        guard let data = defaults.data(forKey: key) else { return }
        for item in (try? JSONDecoder().decode([PendingExpense].self, from: data)) ?? [] where defaults.object(forKey: entryPrefix + item.id) == nil { append(item, to: defaults) }
        defaults.removeObject(forKey: key)
    }
}
