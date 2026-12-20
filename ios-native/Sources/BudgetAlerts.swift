import Foundation
import UserNotifications

/// Local notifications when a budget category reaches 80% and 100% of what is available this month.
/// Off by default. Each level fires once per category per month, so crossing 80% and later 100% gives two alerts at most.
@MainActor
enum BudgetAlerts {
    static let key = "cuadra.budgetAlerts"
    private static let sentKey = "cuadra.budgetAlerts.sent"
    nonisolated private static func scopedKey(_ uid: String) -> String { "\(sentKey).\(uid)" }

    /// What was already sent for this account. The state used to be one list for the whole phone: the first account to
    /// read it takes it over, so nobody gets the same alerts again after the update.
    nonisolated static func loadSent(_ defaults: UserDefaults, uid: String) -> [String: Int] {
        if let own = defaults.dictionary(forKey: scopedKey(uid)) as? [String: Int] { return own }
        let legacy = defaults.dictionary(forKey: sentKey) as? [String: Int] ?? [:]
        if defaults.object(forKey: sentKey) != nil { defaults.set(legacy, forKey: scopedKey(uid)); defaults.removeObject(forKey: sentKey) }
        return legacy
    }
    static var enabled: Bool { UserDefaults.standard.bool(forKey: key) }

    enum Level: Int { case warning = 80, over = 100 }

    struct Line: Equatable { let category: String; let available: Double; let spent: Double }
    struct Alert: Equatable { let category: String; let level: Level; let available: Double; let spent: Double }

    /// Level reached by spending against what is available. Nil under 80% or with nothing planned.
    nonisolated static func level(spent: Double, available: Double) -> Level? {
        guard available > 0, spent > 0 else { return nil }
        let ratio = spent / available
        if ratio >= 1 { return .over }
        return ratio >= 0.8 ? .warning : nil
    }

    /// Alerts not sent yet. `sent` maps "month|category" to the highest level already sent, so a jump straight past 100% sends one alert, not two.
    nonisolated static func pending(_ lines: [Line], month: String, sent: [String: Int]) -> [Alert] {
        lines.compactMap { line in
            guard let reached = level(spent: line.spent, available: line.available), reached.rawValue > (sent["\(month)|\(line.category)"] ?? 0) else { return nil }
            return Alert(category: line.category, level: reached, available: line.available, spent: line.spent)
        }
    }

    nonisolated static func content(_ alert: Alert, hidden: Bool, money: (Double) -> String) -> (title: String, body: String) {
        let title = trf(alert.level == .over ? "Superaste el presupuesto de %@" : "Vas cerca del límite en %@", tr(alert.category))
        if hidden { return (title, "") }
        let percent = Int((alert.spent / alert.available * 100).rounded())
        return (title, trf("Llevas %@ de %@ (%lld%%)", money(alert.spent), money(alert.available), percent))
    }

    static func toggle(_ on: Bool) async {
        guard on else { return }
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        if !granted { UserDefaults.standard.set(false, forKey: key) }
    }

    /// Call after an expense is saved. Sends what crossed a level and remembers it.
    static func check(store: Store) async {
        guard enabled, !store.isDemo else { return }
        let month = Fmt.month.string(from: Date())
        let defaults = UserDefaults.standard
        let uid = store.activeUid ?? ""
        var sent = loadSent(defaults, uid: uid)
        sent = sent.filter { $0.key.hasPrefix(month + "|") }
        let due = pending(lines(store, month: month), month: month, sent: sent)
        guard !due.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = ForegroundPresenter.shared
        let hidden = WidgetSync.isHidden(defaults)
        for alert in due {
            let text = content(alert, hidden: hidden) { moneyText($0) }
            let note = UNMutableNotificationContent()
            note.title = text.title; note.body = text.body; note.sound = .default
            do {
                try await center.add(UNNotificationRequest(identifier: "cuadra-alert.\(month).\(alert.category).\(alert.level.rawValue)", content: note, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)))
                sent["\(month)|\(alert.category)"] = alert.level.rawValue
            } catch { Diagnostics.shared.record("budget_alert_failed", ["category": alert.category]) }
        }
        defaults.set(sent, forKey: scopedKey(uid))
    }

    /// Same availability the Budget screen shows: this month's plan plus any rolled-over amount.
    private static func lines(_ store: Store, month: String) -> [Line] {
        let last = Fmt.month.string(from: Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date())
        func spent(_ category: String, _ prefix: String) -> Double {
            Aggregates.spent(in: Catalog.budgetCategories(for: category), monthPrefix: prefix, store.transactions) { store.converted($0, from: $1) }
        }
        return store.budgets.filter { $0.plannedCents > 0 }.map { row in
            let planned = Double(row.plannedCents) / 100
            let lastPlan = store.lastMonthBudgets.first { $0.category == row.category }.map { Double($0.plannedCents) / 100 } ?? planned
            let carry = BudgetMath.carryIn(rollover: row.rollover ?? false, planned: lastPlan, spentLastMonth: spent(row.category, last))
            return Line(category: row.category, available: planned + carry, spent: spent(row.category, month))
        }
    }
}

/// Shows alerts as a banner while the app is open, so one raised from inside the app is not lost.
final class ForegroundPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ForegroundPresenter()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}
