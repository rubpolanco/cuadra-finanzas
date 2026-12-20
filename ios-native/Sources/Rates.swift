import Foundation

/// Daily reference exchange rates from the open ExchangeRate-API endpoint (open.er-api.com).
/// The request carries only the base currency code: no account, device or user data.
enum RatesService {
    struct Table: Equatable { var perBase: [String: Double]; var updated: Date }

    static func url(base: String) -> URL? { URL(string: "https://open.er-api.com/v6/latest/\(base)") }

    static func parse(_ data: Data, now: Date = Date()) -> Table? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["result"] as? String == "success",
              let rates = json["rates"] as? [String: Double], !rates.isEmpty else { return nil }
        let stamp = (json["time_last_update_unix"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? now
        return Table(perBase: rates, updated: stamp)
    }

    /// Cuadra stores how many base units one unit of a currency is worth, so each table entry is inverted.
    /// Currencies the user typed by hand are left alone.
    static func apply(_ table: Table, codes: Set<String>, base: String, manual: Set<String>) -> [String: Double] {
        var out: [String: Double] = [:]
        for code in codes where code != base && !manual.contains(code) {
            if let per = table.perBase[code], per > 0 { out[code] = 1 / per }
        }
        return out
    }

    static func fetch(base: String) async -> Table? {
        guard let url = url(base: base) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data)
    }
}

extension Store {
    static let ratesUpdatedKey = "cuadra.ratesUpdated"
    static let ratesTriedKey = "cuadra.ratesTried"
    static let ratesAutoKey = "cuadra.ratesAuto"
    private static let manualKey = "cuadra.rates.manual"

    static var manualRates: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: manualKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: manualKey) }
    }
    static func markManual(_ code: String) { manualRates.insert(code) }
    static var ratesAuto: Bool { UserDefaults.standard.object(forKey: ratesAutoKey) as? Bool ?? true }
    static var ratesUpdated: Date? {
        let t = UserDefaults.standard.double(forKey: ratesUpdatedKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    private var usedCurrencies: Set<String> {
        Set(accounts.map(\.currency) + debts.map(\.currency) + goals.map(\.currency) + transactions.map(\.currency) + recurringItems.map(\.currency) + loans.map(\.currency))
    }

    /// Downloads today's rates for every currency in use. Returns false when offline or the service refuses.
    @discardableResult func refreshRates() async -> Bool {
        let base = Money.base
        let codes = Set(Self.rates.keys).union(usedCurrencies).subtracting([base])
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.ratesTriedKey)
        guard !codes.isEmpty, let table = await RatesService.fetch(base: base) else { return false }
        for (code, value) in RatesService.apply(table, codes: codes, base: base, manual: Self.manualRates) { Self.rates[code] = value }
        Self.rates[base] = 1
        Self.persistRates()
        UserDefaults.standard.set(table.updated.timeIntervalSince1970, forKey: Self.ratesUpdatedKey)
        objectWillChange.send()
        return true
    }

    /// Once a day at most, and not again within an hour after a failed try.
    func refreshRatesIfDue() async {
        guard Self.ratesAuto, !isDemo, signedIn || isLocal else { return }
        let now = Date().timeIntervalSince1970
        let tried = UserDefaults.standard.double(forKey: Self.ratesTriedKey)
        let updated = UserDefaults.standard.double(forKey: Self.ratesUpdatedKey)
        guard now - tried > 3_600, now - updated > 86_400 else { return }
        await refreshRates()
    }
}
