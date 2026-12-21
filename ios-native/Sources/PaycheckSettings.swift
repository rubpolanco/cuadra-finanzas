import Foundation

/// Choices and history of the paycheck planner, kept on this phone only (paycheck-<uid>.json, file protected).
/// Wiped by sign out, delete account and Erase local data like the other local files. Old files and backups without a field still decode.
struct PaycheckSettings: Codable, Equatable {
    /// What a confirmed plan did, so it is not proposed twice and its envelope top-ups can be taken back.
    struct Confirmed: Codable, Equatable {
        var payDate: String
        var nextPayDate: String
        var paycheckCents: Int
        /// ISO 8601 stamp, so the latest plan is the one an undo applies to.
        var confirmedAt: String
        /// "yyyy-MM" of the budget the top-ups went into.
        var month: String
        /// Cents added to each envelope's plan, by category.
        var envelopeCents: [String: Int]
        /// Cents added to each goal, by goal id, in the goal's own currency.
        var goalCents: [String: Int]
        /// Bills and debt minimums set aside. Not paid by the app.
        var reservedCents: Int

        init(payDate: String, nextPayDate: String, paycheckCents: Int, confirmedAt: String, month: String, envelopeCents: [String: Int] = [:], goalCents: [String: Int] = [:], reservedCents: Int = 0) {
            self.payDate = payDate; self.nextPayDate = nextPayDate; self.paycheckCents = paycheckCents; self.confirmedAt = confirmedAt; self.month = month
            self.envelopeCents = envelopeCents; self.goalCents = goalCents; self.reservedCents = reservedCents
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            payDate = try c.decodeIfPresent(String.self, forKey: .payDate) ?? ""
            nextPayDate = try c.decodeIfPresent(String.self, forKey: .nextPayDate) ?? ""
            paycheckCents = try c.decodeIfPresent(Int.self, forKey: .paycheckCents) ?? 0
            confirmedAt = try c.decodeIfPresent(String.self, forKey: .confirmedAt) ?? ""
            month = try c.decodeIfPresent(String.self, forKey: .month) ?? ""
            envelopeCents = try c.decodeIfPresent([String: Int].self, forKey: .envelopeCents) ?? [:]
            goalCents = try c.decodeIfPresent([String: Int].self, forKey: .goalCents) ?? [:]
            reservedCents = try c.decodeIfPresent(Int.self, forKey: .reservedCents) ?? 0
        }
        enum CodingKeys: String, CodingKey { case payDate, nextPayDate, paycheckCents, confirmedAt, month, envelopeCents, goalCents, reservedCents }
    }

    static let maxConfirmed = 24
    static let maxMapEntries = 60
    static let maxExcluded = 200
    static let maxCents = 10_000_000_000_000

    /// nil follows the schedule of the main recurring income.
    var cadence: PaycheckPlan.Cadence? = nil
    /// "yyyy-MM-dd". Used only while it is later than the pay day being planned.
    var nextPayOverride: String? = nil
    var priority: [PaycheckPlan.Kind] = PaycheckPlan.defaultPriority
    var excludedGoals: [String] = []
    var excludedEnvelopes: [String] = []
    /// By pay date ("yyyy-MM-dd").
    var confirmed: [String: Confirmed] = [:]
    var notify = false

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cadence = (try? c.decodeIfPresent(PaycheckPlan.Cadence.self, forKey: .cadence)) ?? nil
        nextPayOverride = try c.decodeIfPresent(String.self, forKey: .nextPayOverride)
        priority = (try? c.decodeIfPresent([PaycheckPlan.Kind].self, forKey: .priority)) ?? PaycheckPlan.defaultPriority
        excludedGoals = try c.decodeIfPresent([String].self, forKey: .excludedGoals) ?? []
        excludedEnvelopes = try c.decodeIfPresent([String].self, forKey: .excludedEnvelopes) ?? []
        confirmed = try c.decodeIfPresent([String: Confirmed].self, forKey: .confirmed) ?? [:]
        notify = try c.decodeIfPresent(Bool.self, forKey: .notify) ?? false
    }
    enum CodingKeys: String, CodingKey { case cadence, nextPayOverride, priority, excludedGoals, excludedEnvelopes, confirmed, notify }

    var isDefault: Bool { self == PaycheckSettings() }

    /// "yyyy-MM-dd" of a pay date, the key of `confirmed`.
    static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    static func isDayKey(_ text: String) -> Bool {
        let p = text.split(separator: "-", omittingEmptySubsequences: false)
        guard text.utf8.count == 10, p.count == 3, p[0].count == 4, p[1].count == 2, p[2].count == 2,
              let m = Int(p[1]), let d = Int(p[2]), Int(p[0]) != nil else { return false }
        return (1...12).contains(m) && (1...31).contains(d)
    }

    /// The most recent confirmed plan, the only one an undo applies to.
    var latestConfirmed: Confirmed? { confirmed.values.max { ($0.confirmedAt, $0.payDate) < ($1.confirmedAt, $1.payDate) } }

    /// Held to sane sizes and shapes: a file or backup from outside cannot grow the state or carry odd keys.
    func sanitized() -> PaycheckSettings {
        var out = self
        if let day = out.nextPayOverride, !Self.isDayKey(day) { out.nextPayOverride = nil }
        out.priority = PaycheckPlan.normalized(out.priority)
        func clean(_ list: [String]) -> [String] {
            var seen = Set<String>()
            return Array(list.filter { !$0.isEmpty && $0.utf8.count <= 80 && seen.insert($0).inserted }.prefix(Self.maxExcluded))
        }
        out.excludedGoals = clean(out.excludedGoals)
        out.excludedEnvelopes = clean(out.excludedEnvelopes)
        func cents(_ map: [String: Int]) -> [String: Int] {
            Dictionary(uniqueKeysWithValues: map.filter { !$0.key.isEmpty && $0.key.utf8.count <= 80 && $0.value > 0 }.sorted { $0.key < $1.key }.prefix(Self.maxMapEntries).map { ($0.key, min($0.value, Self.maxCents)) })
        }
        var kept: [String: Confirmed] = [:]
        for (key, value) in confirmed where Self.isDayKey(key) {
            var v = value
            v.payDate = key
            if !Self.isDayKey(v.nextPayDate) { v.nextPayDate = key }
            v.paycheckCents = min(max(0, v.paycheckCents), Self.maxCents)
            v.reservedCents = min(max(0, v.reservedCents), Self.maxCents)
            v.confirmedAt = String(v.confirmedAt.prefix(40)); v.month = String(v.month.prefix(7))
            v.envelopeCents = cents(v.envelopeCents); v.goalCents = cents(v.goalCents)
            kept[key] = v
        }
        if kept.count > Self.maxConfirmed {
            for key in kept.keys.sorted().prefix(kept.count - Self.maxConfirmed) { kept[key] = nil }
        }
        out.confirmed = kept
        return out
    }

    /// For restores: plans already here are kept, plans from the file that are missing are added.
    mutating func mergeConfirmed(_ other: PaycheckSettings) {
        for (key, value) in other.confirmed where confirmed[key] == nil { confirmed[key] = value }
        self = sanitized()
    }
}

extension Persistence {
    @discardableResult
    static func savePaycheck(_ settings: PaycheckSettings, uid: String) -> Bool {
        guard let url = fileURL("paycheck-\(uid)") else { return false }
        if settings.isDefault { try? FileManager.default.removeItem(at: url); return true }
        do { try JSONEncoder().encode(settings).write(to: url, options: [.atomic, .completeFileProtection]); return true }
        catch { Diagnostics.shared.record("persist_failed", ["file": "paycheck", "error": String(describing: type(of: error))]); return false }
    }
    static func loadPaycheck(uid: String) -> PaycheckSettings? { load(PaycheckSettings.self, name: "paycheck-\(uid)")?.sanitized() }
}
