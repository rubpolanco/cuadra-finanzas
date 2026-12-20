import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en", spanish = "es"
    var id: String { rawValue }
    var locale: Locale { AppLocale.locale(language: self, country: AppLocale.country) }
    var label: String { self == .english ? "English" : "Español" }
    var short: String { self == .english ? "EN" : "ES" }
    /// First launch follows the device language; the user's pick wins afterward.
    static var current: AppLanguage {
        if let raw = UserDefaults.standard.string(forKey: "cuadra.lang"), let value = AppLanguage(rawValue: raw) { return value }
        return (Locale.preferredLanguages.first ?? "en").hasPrefix("es") ? .spanish : .english
    }
}

/// Compact ES | EN switch used on the sign in screen.
struct LanguagePill: View {
    @AppStorage("cuadra.lang") private var raw = AppLanguage.current.rawValue
    @Namespace private var ns
    var onDark = false
    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppLanguage.allCases) { lang in
                Button { withAnimation(.snappy(duration: 0.25)) { raw = lang.rawValue }; Diagnostics.shared.record("language", ["to": lang.rawValue]) } label: {
                    Text(lang.short).font(.ui(.caption, .bold))
                        .foregroundStyle(raw == lang.rawValue ? Color(hex: 0x06162F) : (onDark ? .white : .secondary))
                        .frame(width: 40, height: 30)
                        .background { if raw == lang.rawValue { Capsule().fill(onDark ? Color.white : Color.white).matchedGeometryEffect(id: "lang", in: ns) } }
                }.buttonStyle(.plain).accessibilityLabel(lang.label)
            }
        }
        .padding(3).background(onDark ? Color.white.opacity(0.14) : Color.gray.opacity(0.15), in: Capsule())
    }
}

private let englishBundle: Bundle? = Bundle.main.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:))

/// Looks a Spanish source string up in the active language; Spanish passes through.
func tr(_ key: String) -> String {
    guard AppLanguage.current == .english, let bundle = englishBundle else { return key }
    return bundle.localizedString(forKey: key, value: key, table: nil)
}

func trf(_ key: String, _ args: CVarArg...) -> String { String(format: tr(key), arguments: args) }
