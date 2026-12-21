import Foundation

extension Persistence {
    /// Assets, valuations and recorded points of one user, in their own file under Application Support (file protected, like the snapshot).
    @discardableResult
    static func saveWealth(_ book: NetWorthBook, uid: String) -> Bool {
        guard let url = fileURL("networth-\(uid)") else { return false }
        if book.isEmpty { try? FileManager.default.removeItem(at: url); return true }
        do { try JSONEncoder().encode(book).write(to: url, options: [.atomic, .completeFileProtection]); return true }
        catch { Diagnostics.shared.record("persist_failed", ["file": "networth", "error": String(describing: type(of: error))]); return false }
    }
    static func loadWealth(uid: String) -> NetWorthBook? { load(NetWorthBook.self, name: "networth-\(uid)") }
}

/// Limits on what a person can type, so the file stays small and readable.
enum NetWorthLimits {
    static let nameLength = 120
    static let notesLength = 500
    static let maxAssets = 200
}

extension Store {
    func reloadWealth() { wealth = activeUid.flatMap { Persistence.loadWealth(uid: $0) } ?? NetWorthBook(); reloadScopes(); reloadCorrections(); reloadPaycheck(); reloadUnusual(); reloadReceipts() }

    private func saveWealth() {
        guard !isDemo, let uid = activeUid else { return }
        if !Persistence.saveWealth(wealth, uid: uid) { storageFailed = true }
    }

    /// Currencies of assets with no exchange rate. Unlike accounts and debts, those assets are left out of the total, not counted 1 to 1.
    var assetCurrenciesMissingRate: Set<String> { Set(wealth.assets.map(\.currency)).filter { Self.rates[$0] == nil } }

    private var wealthConvert: Aggregates.Convert { { [self] amount, currency in converted(amount, from: currency) } }

    func wealthBreakdown(asOf day: String? = nil) -> NetWorth.Breakdown {
        NetWorth.breakdown(accountsBase: accountsTotalBase, netBase: netWorthBase, book: wealth, asOf: day, convert: wealthConvert, missing: assetCurrenciesMissingRate)
    }

    /// Monthly points up to today, for the chart.
    func wealthTimeline(now: Date = Date()) -> [NetWorth.TimelinePoint] {
        let b = wealthBreakdown()
        let today = Self.today(now)
        return NetWorth.timeline(wealth, today: today, current: NetWorthPoint(date: today, accountsNetCents: b.accountsNetCents, assetsCents: b.assets.totalCents), convert: wealthConvert, missing: assetCurrenciesMissingRate)
    }

    /// What Home shows: exactly the old number while there are no assets.
    var netWorthShownBase: Double { wealth.assets.isEmpty ? netWorthBase : Double(wealthBreakdown().totalCents) / 100 }

    static func today(_ now: Date = Date()) -> String { Fmt.day.string(from: now) }

    /// Keeps today's point up to date. Called after data changes; does nothing until the app has something to measure.
    func recordNetWorth(now: Date = Date()) {
        guard isActive, !isDemo, !(accounts.isEmpty && debts.isEmpty && wealth.assets.isEmpty) else { return }
        let b = wealthBreakdown()
        var book = wealth
        guard NetWorth.record(&book, today: Self.today(now), accountsNetCents: b.accountsNetCents, assetsCents: b.assets.totalCents) else { return }
        wealth = book
        saveWealth()
    }

    private func wealthEdited(from day: String) {
        NetWorth.revalue(&wealth, from: day, convert: wealthConvert, missing: assetCurrenciesMissingRate)
        saveWealth()
        recordNetWorth()
    }

    /// Adds or updates an asset. A first value, when given, is recorded on `day`. Returns false when the input is not acceptable.
    @discardableResult
    func saveAsset(_ asset: Asset, valueCents: Int? = nil, on day: String = Fmt.day.string(from: Date())) -> Bool {
        var clean = asset
        clean.name = String(asset.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(NetWorthLimits.nameLength))
        clean.notes = asset.notes.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(NetWorthLimits.notesLength)) }.flatMap { $0.isEmpty ? nil : $0 }
        clean.costBasisCents = asset.costBasisCents.map { NetWorth.cap(max($0, 0)) }
        guard !clean.name.isEmpty, !clean.currency.isEmpty else { return false }
        if let i = wealth.assets.firstIndex(where: { $0.id == clean.id }) { wealth.assets[i] = clean }
        else {
            guard wealth.assets.count < NetWorthLimits.maxAssets else { return false }
            wealth.assets.append(clean)
        }
        if let valueCents { return setValuation(assetId: clean.id, on: day, valueCents: valueCents) }
        wealthEdited(from: "1900-01-01")
        return true
    }

    func deleteAsset(_ id: String) {
        wealth.assets.removeAll { $0.id == id }
        wealth.valuations.removeAll { $0.assetId == id }
        wealthEdited(from: "1900-01-01")
    }

    /// Records what an asset is worth on a day. A second value for the same day replaces the first. The day cannot be in the future.
    @discardableResult
    func setValuation(assetId: String, on day: String, valueCents: Int) -> Bool {
        guard NetWorth.isValidDay(day), day <= Self.today(), wealth.assets.contains(where: { $0.id == assetId }) else { return false }
        let v = Valuation(id: UUID().uuidString, assetId: assetId, date: day, valueCents: NetWorth.cap(valueCents))
        if let i = wealth.valuations.firstIndex(where: { $0.assetId == assetId && $0.date == day }) { wealth.valuations[i].valueCents = v.valueCents }
        else { wealth.valuations.append(v) }
        wealthEdited(from: day)
        return true
    }

    func deleteValuation(_ id: String) {
        guard let v = wealth.valuations.first(where: { $0.id == id }) else { return }
        wealth.valuations.removeAll { $0.id == id }
        wealthEdited(from: v.date)
    }

    /// Joins assets and points from a backup into what is here. Used by restore and when local data moves to an account.
    func mergeWealth(_ incoming: NetWorthBook) {
        wealth = NetWorth.merged(wealth, incoming)
        saveWealth()
    }
}
