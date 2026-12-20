import Foundation
import UserNotifications

/// A note on the 1st of each month saying last month's summary is ready. It carries no amounts, because the
/// text is fixed when it is scheduled, and so it is safe on the lock screen.
@MainActor
enum MonthSummaryReminder {
    static let key = "cuadra.monthSummary"
    private static let prefix = "cuadra-summary."
    static var enabled: Bool { UserDefaults.standard.bool(forKey: key) }

    static func toggle(_ on: Bool) async {
        if on {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            if granted { await schedule() } else { UserDefaults.standard.set(false, forKey: key) }
        } else {
            await clear()
        }
    }

    static func clear() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) })
    }

    /// Rebuilds the next 12 notes. Safe to call on every launch, so the window keeps rolling forward.
    static func schedule() async {
        guard enabled else { return }
        await clear()
        let calendar = Calendar.current
        let center = UNUserNotificationCenter.current()
        for fire in MonthSummary.fireDates(after: Date()) {
            guard let last = calendar.date(byAdding: .month, value: -1, to: fire) else { continue }
            let content = UNMutableNotificationContent()
            content.title = trf("Tu resumen de %@ está listo", Spanish.monthYear.string(from: last))
            content.body = tr("Mira en qué se fue tu dinero y cuánto ahorraste.")
            content.sound = .default
            let parts = calendar.dateComponents([.year, .month, .day, .hour], from: fire)
            try? await center.add(UNNotificationRequest(identifier: "\(prefix)\(parts.year ?? 0)-\(parts.month ?? 0)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }
}
