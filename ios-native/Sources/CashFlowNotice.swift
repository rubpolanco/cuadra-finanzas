import Foundation
import UserNotifications

/// Optional local note "saldo bajo previsto": one per projected crossing date, scheduled for 9:00 the day before.
/// Off by default. The text carries no amounts.
@MainActor
enum CashFlowNotice {
    nonisolated static let prefix = "cuadra-cash."
    static let notifiedKey = "cuadra.cash.notified"

    struct Plan: Equatable {
        let id: String
        let fire: Date
        let dayKey: String
        /// The day the balance crosses the limit; the note names this day, not the day it fires.
        let crossing: Date
    }

    /// Nothing without a crossing, or when this crossing date was already announced. A crossing that is today or tomorrow fires in a minute.
    nonisolated static func plan(firstLowDate: Date?, now: Date, notified: String?, calendar: Calendar = .current) -> Plan? {
        guard let low = firstLowDate else { return nil }
        let p = calendar.dateComponents([.year, .month, .day], from: low)
        let key = String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
        guard key != notified else { return nil }
        let before = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: low)) ?? low
        let nine = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: before) ?? before
        return Plan(id: prefix + key, fire: max(nine, now.addingTimeInterval(60)), dayKey: key, crossing: low)
    }

    /// The note fires the day before the crossing, so the date in the text must come from the crossing itself.
    static func body(for crossing: Date) -> String {
        trf("Tu saldo previsto baja del límite el %@. Revisa tu flujo de caja.", crossing.formatted(.dateTime.day().month(.wide).locale(AppLanguage.current.locale)))
    }

    static func toggle(_ on: Bool, store: Store) async {
        if on {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            if !granted { UserDefaults.standard.set(false, forKey: CashFlowSettings.notifyKey) }
        }
        await refresh(store: store)
    }

    static func refresh(store: Store) async {
        let center = UNUserNotificationCenter.current()
        let defaults = UserDefaults.standard
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        guard CashFlowSettings.notifyEnabled(defaults), !store.isDemo else {
            center.removePendingNotificationRequests(withIdentifiers: pending)
            return
        }
        let now = Date()
        let out = CashFlowPlan.current(store: store, now: now)
        let crossing = out.hasData ? out.result.firstLowDate : nil
        let planned = plan(firstLowDate: crossing, now: now, notified: defaults.string(forKey: notifiedKey))
        // Drop notes for dates that no longer apply; keep one already waiting for the current date.
        let wanted = crossing.map { c -> String in let p = Calendar.current.dateComponents([.year, .month, .day], from: c); return prefix + String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0) }
        center.removePendingNotificationRequests(withIdentifiers: pending.filter { $0 != wanted })
        guard let planned, !pending.contains(planned.id) else { return }
        let content = UNMutableNotificationContent()
        content.title = tr("Saldo bajo previsto")
        content.body = body(for: planned.crossing)
        content.sound = .default
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: planned.fire)
        if (try? await center.add(UNNotificationRequest(identifier: planned.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))) != nil {
            defaults.set(planned.dayKey, forKey: notifiedKey)
        }
    }
}
