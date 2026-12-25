import SwiftUI

enum AppTheme: String, CaseIterable {
    case system, light, dark, amoled
    var label: String {
        switch self {
        case .system: return "Sistema"
        case .light: return "Claro"
        case .dark: return "Oscuro"
        case .amoled: return "AMOLED"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark, .amoled: return .dark
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

struct CuadraTheme {
    let isDark: Bool
    let paper, surface, raised, ink, muted, line, accent, orange, navy: Color
    static func resolve(_ theme: AppTheme, system: ColorScheme) -> CuadraTheme {
        let dark = theme != .light && (theme == .dark || theme == .amoled || system == .dark)
        if theme == .amoled {
            return CuadraTheme(isDark: true, paper: .black, surface: .black, raised: Color(hex: 0x121212), ink: Color(hex: 0xF5F5F7), muted: Color(hex: 0xA1A1AA), line: Color(hex: 0x26262B), accent: Color(hex: 0x4F9CE9), orange: Color(hex: 0xF07C1E), navy: .black)
        }
        if dark {
            return CuadraTheme(isDark: true, paper: Color(hex: 0x081120), surface: Color(hex: 0x101C30), raised: Color(hex: 0x16263F), ink: Color(hex: 0xE9F0F8), muted: Color(hex: 0x9DB0C8), line: Color(hex: 0x223650), accent: Color(hex: 0x4F9CE9), orange: Color(hex: 0xF07C1E), navy: Color(hex: 0x0D2242))
        }
        return CuadraTheme(isDark: false, paper: Color(hex: 0xF4F7FB), surface: .white, raised: Color(hex: 0xEAF3FD), ink: Color(hex: 0x0A1B33), muted: Color(hex: 0x5B6B82), line: Color(hex: 0xE3E9F1), accent: Color(hex: 0x1565C8), orange: Color(hex: 0xF07C1E), navy: Color(hex: 0x06162F))
    }
}

extension CuadraTheme {
    /// Text-safe tones: at least 4.5:1 on the page and card backgrounds (checked in the unit tests).
    var incomeText: Color { isDark ? Color(hex: 0x4FC08D) : Color(hex: 0x1B7049) }
    var dangerText: Color { isDark ? Color(hex: 0xF07878) : Color(hex: 0xB82E2E) }
    var warnText: Color { isDark ? Color(hex: 0xF07C1E) : Color(hex: 0xA84B08) }

    /// Shared tones for the money path and hero surfaces. Keeping these here prevents
    /// light, dark and AMOLED screens from drifting into separate visual languages.
    var heroStart: Color { isDark ? Color(hex: 0x0E3A7A) : Color(hex: 0x1557A6) }
    var heroEnd: Color { isDark ? Color(hex: 0x06162F) : Color(hex: 0x0A1B33) }
    var onHeroSecondary: Color { isDark ? Color(hex: 0xB7C9E2) : Color(hex: 0xC6D8F0) }
}

struct ThemeKey: EnvironmentKey { static let defaultValue = CuadraTheme.resolve(.light, system: .light) }
extension EnvironmentValues { var cuadraTheme: CuadraTheme { get { self[ThemeKey.self] } set { self[ThemeKey.self] = newValue } } }

enum Fmt {
    static let day = make("yyyy-MM-dd")
    static let month = make("yyyy-MM")
    private static func make(_ format: String) -> DateFormatter {
        let f = DateFormatter(); f.dateFormat = format; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }
}

private var moneyFormatters: [String: NumberFormatter] = [:]

func moneyText(_ value: Double, currency: String = Money.base) -> String {
    let locale = AppLocale.current
    let cacheKey = "\(locale.identifier)|\(currency)"
    let formatter: NumberFormatter
    if let cached = moneyFormatters[cacheKey] { formatter = cached } else {
        formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        formatter.locale = locale
        moneyFormatters[cacheKey] = formatter
    }
    return formatter.string(from: NSNumber(value: value)) ?? "\(currency) \(Int(value))"
}

extension View {
    /// Blurs amounts in privacy mode and hides them from VoiceOver so the blur is not bypassed.
    func privacy(_ on: Bool, radius: CGFloat = 5) -> some View {
        blur(radius: on ? radius : 0).accessibilityHidden(on)
    }
}
