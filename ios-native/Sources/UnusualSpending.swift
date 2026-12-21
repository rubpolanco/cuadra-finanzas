import Foundation

/// Device-local choices for unusual spending alerts (file unusual-<uid>.json, never uploaded).
/// Plain value so the engine can take it as input and tests can build it directly.
struct UnusualState: Codable, Equatable {
    enum Sensitivity: String, Codable, Equatable, CaseIterable { case normal, fewer }
    static let maxList = 500

    /// Finding ids the user dismissed.
    var dismissed: [String] = []
    /// "kind|merchantKey" pairs the user marked as normal.
    var silenced: [String] = []
    /// Explicit per-kind choices; a kind without an entry follows `UnusualSpending.Kind.defaultOn`.
    var kinds: [String: Bool] = [:]
    var sensitivity: Sensitivity = .normal
    /// Local notification when a new finding appears. Off by default.
    var notify = false
    /// Findings already announced, and the day the last note went out (one per day).
    var notified: [String] = []
    var lastNotifiedOn: String? = nil

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dismissed = try c.decodeIfPresent([String].self, forKey: .dismissed) ?? []
        silenced = try c.decodeIfPresent([String].self, forKey: .silenced) ?? []
        kinds = try c.decodeIfPresent([String: Bool].self, forKey: .kinds) ?? [:]
        sensitivity = (try? c.decodeIfPresent(Sensitivity.self, forKey: .sensitivity)) ?? .normal
        notify = try c.decodeIfPresent(Bool.self, forKey: .notify) ?? false
        notified = try c.decodeIfPresent([String].self, forKey: .notified) ?? []
        lastNotifiedOn = try c.decodeIfPresent(String.self, forKey: .lastNotifiedOn)
    }
    enum CodingKeys: String, CodingKey { case dismissed, silenced, kinds, sensitivity, notify, notified, lastNotifiedOn }

    var isEmpty: Bool { self == UnusualState() }

    func enabled(_ kind: UnusualSpending.Kind) -> Bool { kinds[kind.rawValue] ?? UnusualSpending.Kind.defaultOn.contains(kind) }

    static func silenceKey(_ kind: UnusualSpending.Kind, merchant: String) -> String { kind.rawValue + "|" + UnusualSpending.merchantKey(merchant) }

    private static func append(_ list: inout [String], _ value: String) {
        guard !list.contains(value) else { return }
        list.append(value)
        if list.count > maxList { list.removeFirst(list.count - maxList) }
    }
    mutating func dismiss(_ id: String) { Self.append(&dismissed, id) }
    mutating func silence(_ kind: UnusualSpending.Kind, merchant: String) { Self.append(&silenced, Self.silenceKey(kind, merchant: merchant)) }
    mutating func markNotified(_ ids: [String]) { for id in ids { Self.append(&notified, id) } }
    mutating func resetSuppressed() { dismissed = []; silenced = [] }
    mutating func setEnabled(_ on: Bool, _ kind: UnusualSpending.Kind) {
        if on == UnusualSpending.Kind.defaultOn.contains(kind) { kinds[kind.rawValue] = nil } else { kinds[kind.rawValue] = on }
    }

    /// Restore: lists are united, local choices win, and a restore never switches notifications on.
    mutating func merge(_ other: UnusualState) {
        for id in other.dismissed.suffix(Self.maxList) { Self.append(&dismissed, id) }
        for key in other.silenced.suffix(Self.maxList) { Self.append(&silenced, key) }
        for (key, value) in other.kinds where kinds[key] == nil { kinds[key] = value }
        if sensitivity == .normal { sensitivity = other.sensitivity }
    }
}

/// Finds charges that look out of the ordinary, with plain rules over the user's own transactions. Pure: no store, no UI, no network.
///
/// Rules, all in whole base-currency cents:
/// - Merchant spike: a charge at a merchant with at least 4 earlier charges there in the past 12 months, flagged when
///   amount >= max(2.5 x median, median + 3 x scaled MAD) and the excess over the median is at least
///   max(500, half the user's typical expense). Scaled MAD is 1.4826 x the median absolute deviation. "Menos avisos" uses 3.5 x, 4 x and a full typical expense.
/// - Category spike: the same rule for one transaction (or one split part) against at least 8 earlier ones in its category. Skipped when the transaction is already a merchant spike.
/// - Duplicate: same merchant, currency and amount, both expenses, one day apart at most. Dates carry no time of day, so one day is the widest gap that is always inside 48 hours.
///   Not flagged for a merchant that repeats like that at least 3 times a year (daily fares), or one that is a known recurring item.
/// - Price increase: SubscriptionDetector says the latest charge went up, by at least 5% (10% with "Menos avisos") and 50 cents.
/// - First large merchant (off by default): the first ever charge at a merchant, at or above the 95th (99th) percentile of the user's
///   expenses of the past 12 months, with at least 30 of them and 60 days of history before it.
/// Only charges of the last `recentDays` are evaluated; older ones stay history. Missing-rate currencies are skipped everywhere.
enum UnusualSpending {
    enum Kind: String, Codable, CaseIterable, Equatable {
        case merchantSpike, categorySpike, duplicate, priceIncrease, firstLarge
        static let defaultOn: Set<Kind> = [.merchantSpike, .categorySpike, .duplicate, .priceIncrease]
    }

    enum Severity: Int, Comparable, Equatable { case low = 1, medium, high
        static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue } }

    /// What the text needs, as data. The UI turns it into a localized sentence.
    struct Reason: Equatable {
        /// This charge, in base cents.
        var amountCents = 0
        /// Median of the earlier charges, the earlier price, or the percentile line, in base cents.
        var typicalCents = 0
        /// How many earlier charges the comparison used.
        var priorCount = 0
        /// Duplicate: days between the two charges.
        var gapDays = 0
    }

    struct Finding: Identifiable, Equatable {
        let id: String
        let kind: Kind
        /// Duplicate: the earlier charge first, the later one last. Otherwise the one transaction.
        let txIds: [String]
        let severity: Severity
        /// The day of the charge that triggered it, "yyyy-MM-dd".
        let date: String
        let merchant: String
        let category: String
        let reason: Reason
    }

    static let minMerchantHistory = 4
    static let minCategoryHistory = 8
    private static let sampleCap = 40
    private static let categoryCap = 100

    static func merchantKey(_ merchant: String) -> String { merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    // MARK: Days (integer, no Date parsing per row)

    private static func isLeap(_ y: Int) -> Bool { (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 }
    private static func daysIn(_ y: Int, _ m: Int) -> Int { m == 2 ? (isLeap(y) ? 29 : 28) : [4, 6, 9, 11].contains(m) ? 30 : 31 }

    /// Days since 1970-01-01 for a proleptic Gregorian date.
    static func civil(_ y: Int, _ m: Int, _ d: Int) -> Int {
        let yy = m <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    /// (day number, day number of the same date one year earlier, clamped to the month length).
    private static func parse(_ s: String) -> (day: Int, back: Int)? {
        var copy = s
        return copy.withUTF8 { parse($0) }
    }

    private static func parse(_ u: UnsafeBufferPointer<UInt8>) -> (day: Int, back: Int)? {
        guard u.count >= 10, u[4] == 45, u[7] == 45 else { return nil }
        func num(_ range: Range<Int>) -> Int? {
            var n = 0
            for i in range { guard u[i] >= 48, u[i] <= 57 else { return nil }; n = n * 10 + Int(u[i] - 48) }
            return n
        }
        guard let y = num(0..<4), let m = num(5..<7), let d = num(8..<10), (1...12).contains(m), d >= 1, d <= daysIn(y, m) else { return nil }
        return (civil(y, m, d), civil(y - 1, m, min(d, daysIn(y - 1, m))))
    }

    // MARK: Robust statistics

    private static func median(_ sorted: [Int]) -> Int {
        guard !sorted.isEmpty else { return 0 }
        let n = sorted.count
        return n % 2 == 1 ? sorted[n / 2] : (sorted[n / 2 - 1] + sorted[n / 2] + 1) / 2
    }

    /// The median of `priors` when `amount` is a spike against them, else nil.
    static func spikeMedian(amount: Int, priors: [Int], typical: Int, sensitivity: UnusualState.Sensitivity) -> Int? {
        let sorted = priors.sorted()
        let m = median(sorted)
        let mad = median(sorted.map { abs($0 - m) }.sorted())
        let fewer = sensitivity == .fewer
        let byRatio = Cents.clamped((Double(m) * (fewer ? 3.5 : 2.5)).rounded(.up))
        let byMAD = m + Cents.clamped((Double(mad) * 1.4826 * (fewer ? 4 : 3)).rounded(.up))
        let minExcess = fewer ? max(1000, typical) : max(500, typical / 2)
        guard amount >= max(byRatio, byMAD), amount - m >= minExcess else { return nil }
        return m
    }

    private static func severity(_ amount: Int, over m: Int) -> Severity {
        let ratio = Double(amount) / Double(max(m, 1))
        return ratio >= 5 ? .high : ratio >= 3 ? .medium : .low
    }

    static func stableID(_ kind: Kind, _ ids: [String], qualifier: String = "") -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in "\(kind.rawValue)|\(ids.joined(separator: ","))|\(qualifier)".utf8 { h ^= UInt64(b); h = h &* 0x100_0000_01b3 }
        return String(format: "u%016llx", h)
    }

    private struct Row {
        let idx: Int
        let ref: String
        let key: String
        let day: Int
        let back: Int
        let cents: Int
    }

    private static func ref(_ tx: Tx) -> String { tx.id ?? "\(tx.merchant)|\(tx.occurredOn)|\(tx.amountCents)" }

    /// Open findings, most serious first, then newest, then by id. `toBase` converts whole cents to the base currency, nil when there is no rate.
    static func detect(transactions: [Tx], recurringNames: [String] = [], state: UnusualState = UnusualState(), now: Date, calendar: Calendar = .current,
                       recentDays: Int = 30, toBase: (Int, String) -> Int?) -> [Finding] {
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        guard let y = parts.year, let m = parts.month, let d = parts.day else { return [] }
        let today = civil(y, m, d)
        let from = today - recentDays
        let yearAgo = civil(y - 1, m, min(d, daysIn(y - 1, m)))

        func tx(_ r: Row) -> Tx { transactions[r.idx] }
        var rows: [Row] = []
        rows.reserveCapacity(transactions.count)
        for (index, tx) in transactions.enumerated() where tx.amountCents < 0 && tx.category != "Transferencia" {
            guard let when = parse(tx.occurredOn), let base = toBase(-tx.amountCents, tx.currency), base > 0 else { continue }
            rows.append(Row(idx: index, ref: ref(tx), key: merchantKey(tx.merchant), day: when.day, back: when.back, cents: base))
        }
        rows.sort { $0.day != $1.day ? $0.day < $1.day : $0.ref < $1.ref }
        let typical = median(rows.filter { $0.day >= yearAgo && $0.day <= today }.map(\.cents).sorted())
        let byMerchant = Dictionary(grouping: rows.indices) { rows[$0].key }

        var out: [Finding] = []
        var spiked = Set<String>()

        if state.enabled(.merchantSpike) || state.enabled(.categorySpike) {
            for (_, group) in byMerchant where group.count > minMerchantHistory {
                for pos in group.indices where rows[group[pos]].day >= from {
                    let row = rows[group[pos]]
                    var priors: [Int] = []
                    var j = pos - 1
                    while j >= 0, priors.count < sampleCap, rows[group[j]].day >= row.back { priors.append(rows[group[j]].cents); j -= 1 }
                    guard priors.count >= minMerchantHistory, let med = spikeMedian(amount: row.cents, priors: priors, typical: typical, sensitivity: state.sensitivity) else { continue }
                    spiked.insert(row.ref)
                    guard state.enabled(.merchantSpike) else { continue }
                    out.append(Finding(id: stableID(.merchantSpike, [row.ref]), kind: .merchantSpike, txIds: [row.ref], severity: severity(row.cents, over: med),
                                       date: tx(row).occurredOn, merchant: tx(row).merchant, category: tx(row).category,
                                       reason: Reason(amountCents: row.cents, typicalCents: med, priorCount: priors.count)))
                }
            }
        }

        if state.enabled(.categorySpike) {
            // One entry per category part, so a split transaction counts in each of its categories.
            var byCategory: [String: [(row: Int, cents: Int)]] = [:]
            for i in rows.indices {
                let row = rows[i], t = tx(row)
                if t.splits != nil, let split = Aggregates.splitParts(t, toBase: { toBase($0, t.currency) ?? 0 }) {
                    for part in split where part.cents > 0 { byCategory[part.category, default: []].append((i, part.cents)) }
                } else {
                    byCategory[t.category, default: []].append((i, row.cents))
                }
            }
            for (category, list) in byCategory where list.count > minCategoryHistory {
                for pos in list.indices where rows[list[pos].row].day >= from {
                    let row = rows[list[pos].row]
                    guard !spiked.contains(row.ref) else { continue }
                    var priors: [Int] = []
                    var j = pos - 1
                    while j >= 0, priors.count < categoryCap, rows[list[j].row].day >= row.back { priors.append(list[j].cents); j -= 1 }
                    guard priors.count >= minCategoryHistory, let med = spikeMedian(amount: list[pos].cents, priors: priors, typical: typical, sensitivity: state.sensitivity) else { continue }
                    out.append(Finding(id: stableID(.categorySpike, [row.ref], qualifier: category), kind: .categorySpike, txIds: [row.ref], severity: severity(list[pos].cents, over: med),
                                       date: tx(row).occurredOn, merchant: tx(row).merchant, category: category,
                                       reason: Reason(amountCents: list[pos].cents, typicalCents: med, priorCount: priors.count)))
                }
            }
        }

        if state.enabled(.duplicate) {
            let known = Set(recurringNames.map(merchantKey))
            struct Same: Hashable { let key: String; let currency: String; let cents: Int }
            var same: [Same: [Int]] = [:]
            for i in rows.indices { let t = tx(rows[i]); same[Same(key: rows[i].key, currency: t.currency, cents: t.amountCents), default: []].append(i) }
            var pairs: [(a: Int, b: Int)] = []
            for (_, list) in same where list.count > 1 {
                for k in 1..<list.count where rows[list[k]].day - rows[list[k - 1]].day <= 1 { pairs.append((list[k - 1], list[k])) }
            }
            var habit: [String: Int] = [:]
            for p in pairs where rows[p.b].day >= yearAgo { habit[rows[p.b].key, default: 0] += 1 }
            for p in pairs where rows[p.b].day >= from {
                let a = rows[p.a], b = rows[p.b]
                guard !known.contains(b.key), (habit[b.key] ?? 0) < 3 else { continue }
                out.append(Finding(id: stableID(.duplicate, [a.ref, b.ref]), kind: .duplicate, txIds: [a.ref, b.ref], severity: .high, date: tx(b).occurredOn,
                                   merchant: tx(b).merchant, category: tx(b).category, reason: Reason(amountCents: b.cents, typicalCents: a.cents, priorCount: 1, gapDays: b.day - a.day)))
            }
        }

        if state.enabled(.priceIncrease) {
            // Only merchants whose charges already keep to a weekly, monthly or yearly rhythm go to the detector (its own first test), so a big history stays cheap.
            let horizon = today - 400
            var recent: [Tx] = []
            for (_, group) in byMerchant {
                var days: [Int] = []
                for i in group where rows[i].day >= horizon && days.last != rows[i].day { days.append(rows[i].day) }
                guard days.count >= 2 else { continue }
                let gaps = zip(days, days.dropFirst()).map { $1 - $0 }
                guard [(7, 2, 3), (30, 5, 3), (365, 15, 2)].contains(where: { rhythm in days.count >= rhythm.2 && gaps.allSatisfy { abs($0 - rhythm.0) <= rhythm.1 } }) else { continue }
                for i in group where rows[i].day >= horizon { recent.append(tx(rows[i])) }
            }
            let convert: Aggregates.Convert = { amount, currency in toBase(Cents.from(amount), currency).map { Double($0) / 100 } ?? 0 }
            for sub in SubscriptionDetector.detect(recent, now: now, calendar: calendar, convert: convert) where sub.priceWentUp {
                guard let before = sub.previousAmount, let last = byMerchant[merchantKey(sub.merchant)]?.last.map({ rows[$0] }), last.day >= from else { continue }
                let latest = Cents.from(sub.amount), prev = Cents.from(before), delta = latest - prev
                let share = state.sensitivity == .fewer ? 0.10 : 0.05
                guard delta >= 50, Double(delta) >= Double(prev) * share else { continue }
                out.append(Finding(id: stableID(.priceIncrease, [last.ref]), kind: .priceIncrease, txIds: [last.ref], severity: Double(delta) >= Double(prev) * 0.25 ? .high : .medium,
                                   date: tx(last).occurredOn, merchant: tx(last).merchant, category: tx(last).category, reason: Reason(amountCents: latest, typicalCents: prev, priorCount: 1)))
            }
        }

        if state.enabled(.firstLarge), let earliest = rows.first?.day {
            let window = rows.filter { $0.day >= yearAgo && $0.day <= today }.map(\.cents).sorted()
            if window.count >= 30 {
                let line = window[min(window.count - 1, Int((Double(window.count) * (state.sensitivity == .fewer ? 0.99 : 0.95)).rounded(.up)) - 1)]
                for (_, group) in byMerchant {
                    let first = rows[group[0]]
                    guard first.day >= from, first.day - earliest >= 60, first.cents >= line, !spiked.contains(first.ref) else { continue }
                    out.append(Finding(id: stableID(.firstLarge, [first.ref]), kind: .firstLarge, txIds: [first.ref], severity: .low, date: tx(first).occurredOn,
                                       merchant: tx(first).merchant, category: tx(first).category, reason: Reason(amountCents: first.cents, typicalCents: line, priorCount: window.count)))
                }
            }
        }

        let hidden = Set(state.dismissed), silenced = Set(state.silenced)
        return out.filter { !hidden.contains($0.id) && !silenced.contains(UnusualState.silenceKey($0.kind, merchant: $0.merchant)) }
            .sorted { $0.severity != $1.severity ? $0.severity > $1.severity : $0.date != $1.date ? $0.date > $1.date : $0.id < $1.id }
    }

    /// Findings from the last `days` days (today included), for the Home card.
    static func recent(_ findings: [Finding], now: Date, days: Int = 14, calendar: Calendar = .current) -> [Finding] {
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        guard let y = parts.year, let m = parts.month, let d = parts.day else { return [] }
        let floor = civil(y, m, d) - (days - 1)
        return findings.filter { parse($0.date).map { $0.day >= floor } ?? false }
    }
}
