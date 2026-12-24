import Foundation

enum PaycheckDismissals {
    private static let prefix = "cuadra.paycheck.dismissed."

    static func dates(uid: String?, defaults: UserDefaults = .standard) -> Set<String> {
        guard let uid else { return [] }
        return Set(defaults.stringArray(forKey: prefix + uid) ?? [])
    }

    static func add(_ date: String, uid: String?, defaults: UserDefaults = .standard) {
        guard let uid, !date.isEmpty else { return }
        var values = dates(uid: uid, defaults: defaults)
        values.insert(date)
        defaults.set(Array(Array(values).sorted().suffix(60)), forKey: prefix + uid)
    }

    static func clear(uid: String?, defaults: UserDefaults = .standard) {
        guard let uid else { return }
        defaults.removeObject(forKey: prefix + uid)
    }
}
