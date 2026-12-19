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

    private static var defaults: UserDefaults? {
        for id in groupCandidates where FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil {
            return UserDefaults(suiteName: id)
        }
        return nil
    }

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
