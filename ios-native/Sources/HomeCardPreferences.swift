import Foundation

enum HomePaycheckPlacement: String, CaseIterable, Identifiable {
    case top
    case afterAccounts
    case bottom
    case hidden

    var id: String { rawValue }

    var title: String {
        switch self {
        case .top: return "Arriba"
        case .afterAccounts: return "Después de cuentas"
        case .bottom: return "Al final"
        case .hidden: return "Ocultar"
        }
    }
}

enum HomeCardPreferences {
    private static let prefix = "cuadra.home.paycheck.placement."

    static func placement(uid: String?, defaults: UserDefaults = .standard) -> HomePaycheckPlacement {
        guard let uid, let value = defaults.string(forKey: prefix + uid), let placement = HomePaycheckPlacement(rawValue: value) else { return .top }
        return placement
    }

    static func save(_ placement: HomePaycheckPlacement, uid: String?, defaults: UserDefaults = .standard) {
        guard let uid else { return }
        defaults.set(placement.rawValue, forKey: prefix + uid)
    }

    static func clear(uid: String?, defaults: UserDefaults = .standard) {
        guard let uid else { return }
        defaults.removeObject(forKey: prefix + uid)
    }
}
