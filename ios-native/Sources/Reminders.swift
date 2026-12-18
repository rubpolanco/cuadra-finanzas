import Foundation
import UserNotifications

@MainActor
enum Reminders {
    static let key = "cuadra.reminders"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: key) }
    private static let prefix = "cuadra."

    static func toggle(_ on: Bool, store: Store) async {
        if on {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            if granted { await reschedule(recurring: store.recurringItems, debts: store.debts) } else { UserDefaults.standard.set(false, forKey: key) }
        } else {
            await clear()
        }
    }

    static func clear() async {
        let center = UNUserNotificationCenter.current()
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    static func reschedule(recurring: [RecurringItem], debts: [Debt]) async {
        guard enabled else { return }
        await clear()
        let center = UNUserNotificationCenter.current()
        let calendar = Calendar.current
        for item in recurring where item.active {
            guard let day = Fmt.day.date(from: item.nextOn) else { continue }
            var parts = calendar.dateComponents([.year, .month, .day], from: day)
            parts.hour = 9
            guard let fire = calendar.date(from: parts), fire > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = item.type == "income" ? tr("Ingreso previsto hoy") : tr("Pago previsto hoy")
            content.body = "\(item.name): \(moneyText(item.amount, currency: item.currency))"
            content.sound = .default
            try? await center.add(UNNotificationRequest(identifier: "\(prefix)rec.\(item.id ?? item.name)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
        for debt in debts {
            guard let due = debt.dueDay, debt.currentCents > 0 else { continue }
            let content = UNMutableNotificationContent()
            content.title = trf("Hoy vence %@", debt.name)
            content.body = trf("Pago mínimo: %@", moneyText(debt.minimum, currency: debt.currency))
            content.sound = .default
            // shortcut: day 29-31 skips months without that day, upgrade to last-day-of-month logic if it matters.
            let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(day: due, hour: 9), repeats: true)
            try? await center.add(UNNotificationRequest(identifier: "\(prefix)debt.\(debt.id ?? debt.name)", content: content, trigger: trigger))
        }
    }
}
