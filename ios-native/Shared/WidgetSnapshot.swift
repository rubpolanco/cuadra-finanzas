import Foundation

/// What the home-screen widget shows. The app writes it into the shared App Group container; the widget only reads it.
struct WidgetSnapshot: Codable, Equatable {
    var updated: Date
    /// Privacy mode is on: the widget shows no amounts.
    var hidden: Bool
    var available: Double
    var spent: Double
    var income: Double
    var currency: String
    var nextBillTitle: String?
    var nextBillAmount: Double?
    var nextBillDate: Date?
    /// Planned and spent in the budgeted categories this month, and what can be spent per remaining day.
    var budgetPlanned: Double? = nil
    var budgetSpent: Double? = nil
    var perDay: Double? = nil
    var daysLeft: Int? = nil
    var topCategories: [CategorySpend]? = nil
    var bills: [BillItem]? = nil
    var goalName: String? = nil
    var goalCurrent: Double? = nil
    var goalTarget: Double? = nil
    var goalCurrency: String? = nil
    /// Up to three frequent expenses for the one-tap widget buttons. Nil until the app has enough history.
    var presets: [QuickPreset]? = nil

    struct CategorySpend: Codable, Equatable { var name: String; var amount: Double }
    struct BillItem: Codable, Equatable { var title: String; var amount: Double; var date: Date }

    /// Synthetic content for the widget gallery and placeholders.
    static var sample: WidgetSnapshot {
        let day: TimeInterval = 86_400
        let now = Date()
        return WidgetSnapshot(updated: now, hidden: false, available: 84_500, spent: 38_200, income: 95_000, currency: "DOP",
                              nextBillTitle: String(localized: "Alquiler"), nextBillAmount: 28_000, nextBillDate: now.addingTimeInterval(3 * day),
                              budgetPlanned: 60_000, budgetSpent: 38_200, perDay: 1_450, daysLeft: 15,
                              topCategories: [CategorySpend(name: String(localized: "Comida"), amount: 14_200), CategorySpend(name: String(localized: "Transporte"), amount: 9_800),
                                              CategorySpend(name: String(localized: "Ocio"), amount: 6_400), CategorySpend(name: String(localized: "Hogar"), amount: 4_900)],
                              bills: [BillItem(title: String(localized: "Alquiler"), amount: 28_000, date: now.addingTimeInterval(3 * day)),
                                      BillItem(title: String(localized: "Internet"), amount: 2_400, date: now.addingTimeInterval(6 * day)),
                                      BillItem(title: String(localized: "Gimnasio"), amount: 1_800, date: now.addingTimeInterval(9 * day))],
                              goalName: String(localized: "Vacaciones"), goalCurrent: 42_000, goalTarget: 100_000, goalCurrency: "DOP")
    }

    private static let key = "widgetSnapshot"

    /// The app group is named after the bundle id. A re-signing tool may change that id, so try the id this
    /// process runs under before the default one, and use the first container that exists.
    static var groupCandidates: [String] {
        var ids: [String] = []
        if var id = Bundle.main.bundleIdentifier {
            if id.hasSuffix(".widget") { id.removeLast(".widget".count) }
            ids.append("group." + id)
        }
        if !ids.contains("group.com.techconnectdr.cuadra") { ids.append("group.com.techconnectdr.cuadra") }
        return ids
    }

    static var defaults: UserDefaults? {
        for id in groupCandidates where FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil {
            return UserDefaults(suiteName: id)
        }
        return nil
    }

    /// The shared App Group defaults, also used for the widget to app hand-off list.
    static var groupDefaults: UserDefaults? { defaults }

    static func load() -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.defaults?.set(data, forKey: Self.key)
    }

    static func clear() { defaults?.removeObject(forKey: key) }
}
