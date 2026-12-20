import Foundation

/// Countries and their currencies, read from the system so the list is complete and localized.
enum RegionCatalog {
    struct Entry: Identifiable, Hashable {
        let code: String
        let name: String
        let currency: String
        var id: String { code }
        var flag: String { RegionCatalog.flag(code) }
    }

    static func currency(for region: String) -> String? {
        guard let code = Locale(identifier: "en_\(region)").currency?.identifier, Locale.commonISOCurrencyCodes.contains(code) else { return nil }
        return code
    }

    /// Every country that has a usable currency, sorted by its name in the app language.
    static func entries(language: AppLanguage = .current) -> [Entry] {
        let names = Locale(identifier: language.rawValue)
        return Locale.Region.isoRegions.compactMap { region -> Entry? in
            let code = region.identifier
            guard code.count == 2, let currency = currency(for: code), let name = names.localizedString(forRegionCode: code) else { return nil }
            return Entry(code: code, name: name, currency: currency)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func name(of code: String, language: AppLanguage = .current) -> String {
        Locale(identifier: language.rawValue).localizedString(forRegionCode: code) ?? code
    }

    /// The device's region when it has a usable currency, otherwise the United States.
    static func suggestedCountry(deviceRegion: String? = Locale.current.region?.identifier) -> String {
        if let deviceRegion, currency(for: deviceRegion) != nil { return deviceRegion }
        return "US"
    }

    static func flag(_ code: String) -> String {
        String(code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }.map(Character.init))
    }
}

/// Where the user is decides how numbers, dates and amounts are written, together with the app language.
enum AppLocale {
    static let countryKey = "cuadra.country"
    static let setupKey = "cuadra.setupDone"

    /// Installs from before the setup screen existed were all set up for the Dominican Republic.
    static var country: String { UserDefaults.standard.string(forKey: countryKey) ?? "DO" }

    static func locale(language: AppLanguage, country: String) -> Locale { Locale(identifier: "\(language.rawValue)_\(country)") }
    static var current: Locale { locale(language: .current, country: country) }
}

extension Store {
    /// Makes `code` the base currency on a fresh install. A currency with no reference rate starts alone: other currencies are added with their own rate.
    static func configureBase(_ code: String) {
        if rates[code] != nil { setBase(code); return }
        rates = [code: 1]
        UserDefaults.standard.set(code, forKey: "cuadra.base")
        persistRates()
    }
}
