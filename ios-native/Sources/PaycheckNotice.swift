import Foundation
import UserNotifications

/// Optional local note on payday: "Llegó tu pago, planifícalo". One per pay date, 9:00 that day, off by default.
/// The text never carries an amount, so nothing shows on the lock screen in private mode or any other.
@MainActor
enum PaycheckNotice {
    nonisolated static let prefix = "cuadra-pay."
    static let notifiedKey = "cuadra.pay.notified"

    struct Plan: Equatable {
        let id: String
        let fire: Date
        let dayKey: String
    }

    /// Nothing when this pay date was already announced, already has a confirmed plan, or is in the past. Today after 9:00 fires in a minute.
    nonisolated static func plan(payDate: Date?, confirmed: Set<String>, now: Date, notified: String?, calendar: Calendar = .current) -> Plan? {
        guard let payDate else { return nil }
        let day = calendar.startOfDay(for: payDate)
        guard day >= calendar.startOfDay(for: now) else { return nil }
        let key = PaycheckSettings.key(day, calendar: calendar)
        guard key != notified, !confirmed.contains(key) else { return nil }
        let nine = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        return Plan(id: prefix + key, fire: max(nine, now.addingTimeInterval(60)), dayKey: key)
    }

    /// The pay day to announce: the next income expected, else one cadence step after the latest one received.
    static func nextPayDay(store: Store, now: Date) -> Date? {
        let found = store.paycheckCandidates(now: now)
        if let coming = found.first(where: { $0.expected }) { return coming.date }
        return found.first.map { store.paycheckNextDate(after: $0.date) }
    }

    static func clear() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) })
    }

    static func toggle(_ on: Bool, store: Store) async {
        if on {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            if !granted { store.updatePaycheck { $0.notify = false } }
        }
        await refresh(store: store)
    }

    static func refresh(store: Store) async {
        let center = UNUserNotificationCenter.current()
        let defaults = UserDefaults.standard
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        let status = await center.notificationSettings().authorizationStatus
        let allowed = status == .authorized || status == .provisional || status == .ephemeral
        guard store.paycheck.notify, allowed, store.isActive, !store.isDemo else {
            center.removePendingNotificationRequests(withIdentifiers: pending)
            return
        }
        let now = Date()
        let planned = plan(payDate: nextPayDay(store: store, now: now), confirmed: Set(store.paycheck.confirmed.keys), now: now, notified: defaults.string(forKey: notifiedKey))
        center.removePendingNotificationRequests(withIdentifiers: pending.filter { $0 != planned?.id })
        guard let planned, !pending.contains(planned.id) else { return }
        let content = UNMutableNotificationContent()
        content.title = tr("Tu próximo pago")
        content.body = tr("Llegó tu pago, planifícalo")
        content.sound = .default
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: planned.fire)
        if (try? await center.add(UNNotificationRequest(identifier: planned.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))) != nil {
            defaults.set(planned.dayKey, forKey: notifiedKey)
        }
    }
}
