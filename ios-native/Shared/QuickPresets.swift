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
}

/// The hand-off list in the shared App Group defaults. The widget only appends; the app drains it.
enum PendingExpenses {
    static let key = "pendingPresetExpenses"
    static let handledKey = "handledPresetExpenses"

    static func append(_ expense: PendingExpense, to defaults: UserDefaults) {
        var all = load(defaults)
        all.append(expense)
        save(all, defaults)
    }

    /// Returns what is waiting and clears the list. An id seen before is skipped, so a repeat never becomes a second expense.
    static func drain(_ defaults: UserDefaults) -> [PendingExpense] {
        var handled = defaults.stringArray(forKey: handledKey) ?? []
        var out: [PendingExpense] = []
        for item in load(defaults) where item.cents > 0 && !handled.contains(item.id) {
            out.append(item)
            handled.append(item.id)
        }
        defaults.set(Array(handled.suffix(200)), forKey: handledKey)
        defaults.removeObject(forKey: key)
        return out
    }

    private static func load(_ defaults: UserDefaults) -> [PendingExpense] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([PendingExpense].self, from: $0) } ?? []
    }
    private static func save(_ items: [PendingExpense], _ defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: key) }
    }
}
