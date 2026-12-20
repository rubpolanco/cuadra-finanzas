import Foundation

/// Kinds of things a person owns besides bank accounts. The raw value is what the file stores.
enum AssetKind: String, Codable, CaseIterable, Identifiable {
    case cash, investment, property, vehicle, crypto, retirement, other
    var id: String { rawValue }
    /// An unknown value from a newer file becomes `other` instead of making the whole file unreadable.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AssetKind(rawValue: raw) ?? .other
    }
    /// Spanish source text, translated when shown.
    var title: String {
        switch self {
        case .cash: return "Efectivo"
        case .investment: return "Inversión"
        case .property: return "Propiedad"
        case .vehicle: return "Vehículo"
        case .crypto: return "Cripto"
        case .retirement: return "Retiro"
        case .other: return "Otro"
        }
    }
    var icon: String {
        switch self {
        case .cash: return "banknote.fill"
        case .investment: return "chart.line.uptrend.xyaxis"
        case .property: return "house.fill"
        case .vehicle: return "car.fill"
        case .crypto: return "bitcoinsign.circle.fill"
        case .retirement: return "hourglass"
        case .other: return "shippingbox.fill"
        }
    }
    /// Kinds where a purchase cost makes sense, so a gain or loss can be shown.
    var tracksCostBasis: Bool { self == .investment || self == .crypto || self == .retirement }
}

/// Something owned that is not a bank account. Its worth over time lives in `Valuation` rows.
struct Asset: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var kind: AssetKind
    var currency: String
    var notes: String? = nil
    /// What was paid, in the asset's own currency. Optional; only used for the gain or loss line.
    var costBasisCents: Int? = nil
}

/// What an asset was worth on a day (`yyyy-MM-dd`), in the asset's currency.
struct Valuation: Identifiable, Codable, Hashable {
    var id: String
    var assetId: String
    var date: String
    var valueCents: Int
}

/// A recorded net worth. Accounts less debts and the assets are kept apart so a past point can be re-priced when a valuation is edited.
struct NetWorthPoint: Codable, Hashable {
    var date: String
    var accountsNetCents: Int
    var assetsCents: Int
    var totalCents: Int { NetWorth.cap(accountsNetCents + assetsCents) }
}

/// Everything this feature keeps on the device: assets, their valuations and the recorded points.
/// Not synced; it travels in the JSON backup as one optional field.
struct NetWorthBook: Codable, Equatable {
    var assets: [Asset] = []
    var valuations: [Valuation] = []
    /// One point per closed month, never rewritten by the app on its own.
    var months: [NetWorthPoint] = []
    /// Last value seen this month. Becomes that month's point when a later month starts.
    var latest: NetWorthPoint? = nil

    init(assets: [Asset] = [], valuations: [Valuation] = [], months: [NetWorthPoint] = [], latest: NetWorthPoint? = nil) {
        self.assets = assets; self.valuations = valuations; self.months = months; self.latest = latest
    }
    /// Every key is optional so a file from an older or newer build still opens.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        assets = try c.decodeIfPresent([Asset].self, forKey: .assets) ?? []
        valuations = try c.decodeIfPresent([Valuation].self, forKey: .valuations) ?? []
        months = try c.decodeIfPresent([NetWorthPoint].self, forKey: .months) ?? []
        latest = try c.decodeIfPresent(NetWorthPoint.self, forKey: .latest)
    }
    private enum Keys: String, CodingKey { case assets, valuations, months, latest }
    var isEmpty: Bool { assets.isEmpty && valuations.isEmpty && months.isEmpty && latest == nil }
    /// Rows, for the backup count.
    var count: Int { assets.count + valuations.count + months.count + (latest == nil ? 0 : 1) }
}

/// Pure net worth math. Money is integer cents; conversion to the base currency happens once per item through `convert`.
enum NetWorth {
    /// Held to about 10^13 units, like `Cents.clamped`, so sums of many rows cannot overflow.
    static func cap(_ cents: Int) -> Int { min(max(cents, -1_000_000_000_000_000), 1_000_000_000_000_000) }

    // MARK: Days

    static func isLeap(_ year: Int) -> Bool { (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 }
    static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 2: return isLeap(year) ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }
    /// Year, month and day of a `yyyy-MM-dd` string. Nil for anything else, including 30 February.
    static func parts(_ day: String) -> (year: Int, month: Int, day: Int)? {
        let p = day.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 3, p[0].count == 4, p[1].count == 2, p[2].count == 2,
              p.allSatisfy({ $0.allSatisfy { ("0"..."9").contains($0) } }),
              let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]),
              (1900...2200).contains(y), (1...12).contains(m), d >= 1, d <= daysInMonth(year: y, month: m) else { return nil }
        return (y, m, d)
    }
    static func isValidDay(_ day: String) -> Bool { parts(day) != nil }
    /// `yyyy-MM` of a day.
    static func monthKey(_ day: String) -> String { String(day.prefix(7)) }
    /// Last day of a `yyyy-MM` month, leap years included.
    static func monthEnd(_ key: String) -> String? {
        guard let p = parts(key + "-01") else { return nil }
        return String(format: "%04d-%02d-%02d", p.year, p.month, daysInMonth(year: p.year, month: p.month))
    }
    /// The month `n` months after (or before, when negative) a `yyyy-MM` key.
    static func shift(_ key: String, by n: Int) -> String? {
        guard let p = parts(key + "-01") else { return nil }
        let index = p.year * 12 + (p.month - 1) + n
        guard index >= 0 else { return nil }
        return String(format: "%04d-%02d", index / 12, index % 12 + 1)
    }

    // MARK: Valuations

    /// The newest valuation of an asset on or before `asOf` (no limit when nil).
    /// With equal dates the one stored last wins, so the most recently entered value is the one used.
    static func latestValuation(of assetId: String, in valuations: [Valuation], asOf: String? = nil) -> Valuation? {
        var best: Valuation?
        for v in valuations where v.assetId == assetId {
            if let asOf, v.date > asOf { continue }
            if let b = best, v.date < b.date { continue }
            best = v
        }
        return best
    }

    struct Assets: Equatable {
        var totalCents = 0
        /// Base-currency cents per kind, only kinds with a value, largest first.
        var byKind: [(kind: AssetKind, cents: Int)] = []
        /// Currencies with no exchange rate. Their assets are not in the total.
        var notIncluded: [String] = []
        static func == (l: Assets, r: Assets) -> Bool {
            l.totalCents == r.totalCents && l.notIncluded == r.notIncluded && l.byKind.count == r.byKind.count && zip(l.byKind, r.byKind).allSatisfy { $0.kind == $1.kind && $0.cents == $1.cents }
        }
    }

    /// Latest value of every asset, converted to the base currency. An asset in a currency listed in `missing` is left out and named.
    static func assets(_ assets: [Asset], _ valuations: [Valuation], asOf: String? = nil, convert: Aggregates.Convert, missing: Set<String>) -> Assets {
        var out = Assets()
        var perKind: [AssetKind: Int] = [:]
        var skipped = Set<String>()
        for asset in assets {
            guard let v = latestValuation(of: asset.id, in: valuations, asOf: asOf) else { continue }
            if missing.contains(asset.currency) { skipped.insert(asset.currency); continue }
            let base = cap(Cents.clamped(convert(Double(v.valueCents), asset.currency)))
            perKind[asset.kind] = cap((perKind[asset.kind] ?? 0) + base)
        }
        out.byKind = perKind.map { (kind: $0.key, cents: $0.value) }.sorted { $0.cents != $1.cents ? $0.cents > $1.cents : $0.kind.rawValue < $1.kind.rawValue }
        out.totalCents = cap(perKind.values.reduce(0, +))
        out.notIncluded = skipped.sorted()
        return out
    }

    struct Breakdown {
        /// Accounts less debts, rounded once from the existing `Store.netWorthBase`, so it is the number the app always showed.
        var accountsNetCents = 0
        var accountsCents = 0
        /// Derived as accounts minus the net, so the rows always add up to the total.
        var debtsCents: Int { accountsCents - accountsNetCents }
        var assets = Assets()
        var totalCents: Int { cap(accountsNetCents + assets.totalCents) }
    }

    /// `accountsBase` and `netBase` are the Doubles the store already computes (`accountsTotalBase`, `netWorthBase`); they are rounded once here.
    static func breakdown(accountsBase: Double, netBase: Double, book: NetWorthBook, asOf: String? = nil, convert: Aggregates.Convert, missing: Set<String>) -> Breakdown {
        Breakdown(accountsNetCents: Cents.clamped(netBase * 100), accountsCents: Cents.clamped(accountsBase * 100),
                  assets: assets(book.assets, book.valuations, asOf: asOf, convert: convert, missing: missing))
    }

    // MARK: Gain or loss

    struct Gain: Equatable {
        var costCents: Int
        var valueCents: Int
        var gainCents: Int { valueCents - costCents }
        /// Tenths of a percent, rounded half away from zero, so 1234 shows as 123.4%. Nil when the cost is not above zero.
        var percentTenths: Int? { costCents > 0 ? ratioTenths(gainCents, costCents) : nil }
    }

    /// Value now against the cost, in the asset's own currency. Nil without a cost or without a valuation.
    static func gain(of asset: Asset, _ valuations: [Valuation]) -> Gain? {
        guard let cost = asset.costBasisCents, let v = latestValuation(of: asset.id, in: valuations) else { return nil }
        return Gain(costCents: cap(cost), valueCents: cap(v.valueCents))
    }

    /// numerator / denominator in tenths of a percent, integer math, half away from zero. Denominator must be above zero.
    static func ratioTenths(_ numerator: Int, _ denominator: Int) -> Int {
        guard denominator > 0 else { return 0 }
        let scaled = abs(numerator) * 1000
        let rounded = (scaled * 2 + denominator) / (denominator * 2)
        return numerator < 0 ? -rounded : rounded
    }

    // MARK: Snapshots

    /// Records today's value. Rules:
    /// - the value of the day is kept as `latest`, replaced on every call the same day;
    /// - when a later month starts, the old `latest` becomes that month's point, unless the month already has one (a past month is never rewritten);
    /// - a date before `latest` (clock moved back) or an invalid date changes nothing.
    /// Returns true when the book changed.
    @discardableResult
    static func record(_ book: inout NetWorthBook, today: String, accountsNetCents: Int, assetsCents: Int) -> Bool {
        guard isValidDay(today) else { return false }
        if let latest = book.latest, latest.date > today { return false }
        let before = book
        if let latest = book.latest, monthKey(latest.date) < monthKey(today), !book.months.contains(where: { monthKey($0.date) == monthKey(latest.date) }) {
            book.months.append(latest)
            book.months.sort { $0.date < $1.date }
        }
        book.latest = NetWorthPoint(date: today, accountsNetCents: cap(accountsNetCents), assetsCents: cap(assetsCents))
        return book != before
    }

    /// After the user edits or deletes a valuation or an asset, the asset part of closed months from that day on is priced again.
    /// The accounts part is left as recorded.
    static func revalue(_ book: inout NetWorthBook, from day: String, convert: Aggregates.Convert, missing: Set<String>) {
        let from = monthKey(day)
        for i in book.months.indices where monthKey(book.months[i].date) >= from {
            book.months[i].assetsCents = assets(book.assets, book.valuations, asOf: book.months[i].date, convert: convert, missing: missing).totalCents
        }
    }

    // MARK: Timeline

    struct TimelinePoint: Equatable, Identifiable {
        var month: String
        var date: String
        var totalCents: Int
        /// Before the first recorded point only the assets are known, built from valuations.
        var assetsOnly: Bool
        var id: String { month }
    }

    /// Recorded points plus today's, with earlier months built from valuations when they come before the first record.
    /// Months in between with no record are simply absent.
    static func timeline(_ book: NetWorthBook, today: String, current: NetWorthPoint, convert: Aggregates.Convert, missing: Set<String>) -> [TimelinePoint] {
        guard isValidDay(today) else { return [] }
        let nowKey = monthKey(today)
        var recorded = book.months.filter { monthKey($0.date) < nowKey }
        recorded.append(NetWorthPoint(date: today, accountsNetCents: current.accountsNetCents, assetsCents: current.assetsCents))
        var out: [TimelinePoint] = []
        if let first = recorded.first, let firstValuation = book.valuations.map(\.date).filter(isValidDay).min() {
            let firstKey = monthKey(first.date)
            var key = monthKey(firstValuation)
            if let floor = shift(firstKey, by: -240), key < floor { key = floor }
            while key < firstKey, let end = monthEnd(key) {
                let a = assets(book.assets, book.valuations, asOf: end, convert: convert, missing: missing)
                if book.valuations.contains(where: { $0.date <= end }) { out.append(TimelinePoint(month: key, date: end, totalCents: a.totalCents, assetsOnly: true)) }
                guard let next = shift(key, by: 1) else { break }
                key = next
            }
        }
        out += recorded.map { TimelinePoint(month: monthKey($0.date), date: $0.date, totalCents: $0.totalCents, assetsOnly: false) }
        return out
    }

    enum Span: Int, CaseIterable, Identifiable {
        case m3 = 3, m6 = 6, m12 = 12, all = 0
        var id: Int { rawValue }
        var title: String { self == .all ? "Todo" : "\(rawValue)M" }
    }

    /// Points of the last `range` months, this month included.
    static func window(_ points: [TimelinePoint], _ range: Span, today: String) -> [TimelinePoint] {
        guard range != .all, let from = shift(monthKey(today), by: -(range.rawValue - 1)) else { return points }
        return points.filter { $0.month >= from }
    }

    struct Change: Equatable {
        var cents: Int
        /// Tenths of a percent against the size of last month's value; nil when that was zero.
        var percentTenths: Int?
    }

    /// This month against the month before. Nil when last month has no full point.
    static func change(_ points: [TimelinePoint], today: String) -> Change? {
        let nowKey = monthKey(today)
        guard let previousKey = shift(nowKey, by: -1),
              let now = points.last(where: { $0.month == nowKey && !$0.assetsOnly }),
              let before = points.last(where: { $0.month == previousKey && !$0.assetsOnly }) else { return nil }
        let delta = cap(now.totalCents - before.totalCents)
        let size = abs(before.totalCents)
        return Change(cents: delta, percentTenths: size > 0 ? ratioTenths(delta, size) : nil)
    }

    /// Union for a restore: new items replace old ones with the same id, closed months already here are kept, the newer latest wins.
    static func merged(_ old: NetWorthBook, _ new: NetWorthBook) -> NetWorthBook {
        var out = old
        out.assets = Backup.union(old.assets, new.assets) { $0.id }
        out.valuations = Backup.union(old.valuations, new.valuations) { $0.id }
        for point in new.months where !out.months.contains(where: { monthKey($0.date) == monthKey(point.date) }) { out.months.append(point) }
        out.months.sort { $0.date < $1.date }
        if let n = new.latest, n.date > (out.latest?.date ?? "") { out.latest = n }
        return out
    }
}
