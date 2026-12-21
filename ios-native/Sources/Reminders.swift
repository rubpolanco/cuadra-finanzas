import Foundation
import UserNotifications

@MainActor
final class LatestReminderSchedule {
    private var task: Task<Void, Never>?

    func replace(with work: @escaping @MainActor () async -> Void) async {
        let previous = task
        previous?.cancel()
        let next = Task { @MainActor in
            await previous?.value
            guard !Task.isCancelled else { return }
            await work()
        }
        task = next
        await next.value
    }
}

@MainActor
enum Reminders {
    static let key = "cuadra.reminders"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: key) }
    private static let prefix = "cuadra."
    private static let schedule = LatestReminderSchedule()

    static func toggle(_ on: Bool, store: Store) async {
        if on {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            if granted { await reschedule(recurring: store.recurringItems, debts: store.debts) } else { UserDefaults.standard.set(false, forKey: key) }
        } else {
            await clear()
        }
    }

    /// Notification text shows on the lock screen, so it carries no amount while private mode or the Face ID lock is on.
    nonisolated static func detail(_ text: String, amount: String, hidden: Bool) -> String {
        hidden ? text : (text.isEmpty ? amount : "\(text): \(amount)")
    }

    static func clear() async {
        await schedule.replace { await removePending() }
    }

    private static func removePending() async {
        let center = UNUserNotificationCenter.current()
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// 9:00 on the day before each coming 1st of the month.
    nonisolated static func eveOfFirst(after now: Date, months: Int = 12, calendar: Calendar = .current) -> [Date] {
        guard let thisMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) else { return [] }
        var result: [Date] = []
        for offset in 1...(months + 1) {
            guard let first = calendar.date(byAdding: .month, value: offset, to: thisMonth),
                  let eve = calendar.date(byAdding: .day, value: -1, to: first),
                  let fire = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: eve), fire > now else { continue }
            result.append(fire)
        }
        return Array(result.prefix(months))
    }

    /// 9:00 on the requested day, clamped to month end. Used for days 29 to 31 because repeating calendar triggers skip short months.
    nonisolated static func monthEndDates(day: Int, after now: Date, months: Int = 6, calendar: Calendar = .current) -> [Date] {
        guard (29...31).contains(day), months > 0,
              let start = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) else { return [] }
        var result: [Date] = []
        for offset in 0..<(months + 2) {
            guard let month = calendar.date(byAdding: .month, value: offset, to: start),
                  let length = calendar.range(of: .day, in: .month, for: month)?.count else { continue }
            var parts = calendar.dateComponents([.year, .month], from: month)
            parts.day = min(day, length); parts.hour = 9
            if let fire = calendar.date(from: parts), fire > now { result.append(fire) }
            if result.count == months { break }
        }
        return result
    }

    static func reschedule(recurring: [RecurringItem], debts: [Debt]) async {
        guard enabled else { return }
        await schedule.replace { await scheduleNow(recurring: recurring, debts: debts) }
    }

    private static func scheduleNow(recurring: [RecurringItem], debts: [Debt]) async {
        await removePending()
        guard !Task.isCancelled else { return }
        let center = UNUserNotificationCenter.current()
        let calendar = Calendar.current
        let hidden = WidgetSync.isHidden(UserDefaults.standard)
        for item in recurring where item.active {
            guard !Task.isCancelled else { return }
            guard let day = Fmt.day.date(from: item.nextOn) else { continue }
            var parts = calendar.dateComponents([.year, .month, .day], from: day)
            parts.hour = 9
            guard let fire = calendar.date(from: parts), fire > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = item.type == "income" ? tr("Ingreso previsto hoy") : tr("Pago previsto hoy")
            content.body = detail(item.name, amount: moneyText(item.amount, currency: item.currency), hidden: hidden)
            content.sound = .default
            try? await center.add(UNNotificationRequest(identifier: "\(prefix)rec.\(item.id ?? item.name)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            // A heads-up the morning before, when there is still time to move money.
            if let eve = calendar.date(byAdding: .day, value: -1, to: fire), eve > Date() {
                let early = UNMutableNotificationContent()
                early.title = item.type == "income" ? tr("Ingreso previsto mañana") : tr("Pago previsto mañana")
                early.body = content.body
                early.sound = .default
                let eveParts = calendar.dateComponents([.year, .month, .day, .hour], from: eve)
                try? await center.add(UNNotificationRequest(identifier: "\(prefix)rec.eve.\(item.id ?? item.name)", content: early, trigger: UNCalendarNotificationTrigger(dateMatching: eveParts, repeats: false)))
            }
        }
        for debt in debts {
            guard !Task.isCancelled else { return }
            guard let due = debt.dueDay, (1...31).contains(due), debt.currentCents > 0 else { continue }
            let content = UNMutableNotificationContent()
            content.title = trf("Hoy vence %@", debt.name)
            content.body = hidden ? "" : trf("Pago mínimo: %@", moneyText(debt.minimum, currency: debt.currency))
            content.sound = .default
            if due >= 29 {
                let now = Date()
                for (index, fire) in monthEndDates(day: due, after: now, calendar: calendar).enumerated() {
                    let parts = calendar.dateComponents([.year, .month, .day, .hour], from: fire)
                    try? await center.add(UNNotificationRequest(identifier: "\(prefix)debt.\(debt.id ?? debt.name).\(index)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
                    guard let eve = calendar.date(byAdding: .day, value: -1, to: fire), eve > now else { continue }
                    let early = UNMutableNotificationContent()
                    early.title = trf("Mañana vence %@", debt.name)
                    early.body = content.body
                    early.sound = .default
                    let eveParts = calendar.dateComponents([.year, .month, .day, .hour], from: eve)
                    try? await center.add(UNNotificationRequest(identifier: "\(prefix)debt.eve.\(debt.id ?? debt.name).\(index)", content: early, trigger: UNCalendarNotificationTrigger(dateMatching: eveParts, repeats: false)))
                }
                continue
            }
            let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(day: due, hour: 9), repeats: true)
            try? await center.add(UNNotificationRequest(identifier: "\(prefix)debt.\(debt.id ?? debt.name)", content: content, trigger: trigger))
            // Day 1 has no fixed "day before" (28 to 31), so those get one dated reminder per coming month.
            if due == 1 {
                for (index, fire) in eveOfFirst(after: Date()).enumerated() {
                    let early = UNMutableNotificationContent()
                    early.title = trf("Mañana vence %@", debt.name)
                    early.body = content.body
                    early.sound = .default
                    let parts = calendar.dateComponents([.year, .month, .day, .hour], from: fire)
                    try? await center.add(UNNotificationRequest(identifier: "\(prefix)debt.eve.\(debt.id ?? debt.name).\(index)", content: early, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
                }
            } else {
                let early = UNMutableNotificationContent()
                early.title = trf("Mañana vence %@", debt.name)
                early.body = content.body
                early.sound = .default
                let eveTrigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(day: due - 1, hour: 9), repeats: true)
                try? await center.add(UNNotificationRequest(identifier: "\(prefix)debt.eve.\(debt.id ?? debt.name)", content: early, trigger: eveTrigger))
            }
        }
    }
}
