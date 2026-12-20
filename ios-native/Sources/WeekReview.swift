import Foundation
import UserNotifications

/// The last seven days against the seven before, plus what needs attention. Pure: no store, no clock.
enum WeekReview {
    struct BudgetLine: Equatable { let category: String; let spentCents: Int; let plannedCents: Int }
    struct CategoryTotal: Equatable { let name: String; let cents: Int }
    struct Review: Equatable {
        var spentCents: Int
        var previousCents: Int
        var topCategories: [CategoryTotal]
        var nearLimit: [BudgetLine]
        var toReview: Int
        var isEmpty: Bool { spentCents == 0 && previousCents == 0 && toReview == 0 }
    }

    /// "yyyy-MM-dd" for `today` shifted by `days`.
    static func day(_ today: Date, _ days: Int, _ calendar: Calendar) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: calendar.date(byAdding: .day, value: days, to: today) ?? today)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    /// `budgets` pairs a budget line with its planned cents and the month's spending in it, both already in the base currency.
    static func make(_ transactions: [Tx], budgets: [BudgetLine], today: Date, calendar: Calendar = .current, convert: Aggregates.Convert) -> Review {
        let weekStart = day(today, -6, calendar), weekEnd = day(today, 0, calendar)
        let prevStart = day(today, -13, calendar), prevEnd = day(today, -7, calendar)
        func inRange(_ a: String, _ b: String) -> [Tx] { transactions.filter { let d = String($0.occurredOn.prefix(10)); return d >= a && d <= b } }
        let week = inRange(weekStart, weekEnd)
        let top = Aggregates.spentByCategory(week, convert: convert).prefix(3).map { CategoryTotal(name: $0.name, cents: Cents.from($0.value)) }
        let near = budgets.filter { $0.plannedCents > 0 && $0.spentCents * 10 >= $0.plannedCents * 8 }
            .sorted { $0.spentCents * $1.plannedCents != $1.spentCents * $0.plannedCents ? $0.spentCents * $1.plannedCents > $1.spentCents * $0.plannedCents : $0.category < $1.category }
        return Review(spentCents: Cents.from(Aggregates.totals(week, convert: convert).spent),
                      previousCents: Cents.from(Aggregates.totals(inRange(prevStart, prevEnd), convert: convert).spent),
                      topCategories: Array(top), nearLimit: Array(near.prefix(5)), toReview: transactions.filter { !$0.reviewed }.count)
    }
}

/// A note each Sunday at 19:00. Fixed text with no amounts, so it is safe on the lock screen.
@MainActor
enum WeekReviewReminder {
    static let key = "cuadra.weekReview"
    private static let prefix = "cuadra-review."
    static var enabled: Bool { UserDefaults.standard.bool(forKey: key) }

    nonisolated static func fireDates(after now: Date, weeks: Int = 12, calendar: Calendar = .current) -> [Date] {
        var out: [Date] = []
        var cursor = now
        while out.count < weeks, let next = calendar.nextDate(after: cursor, matching: DateComponents(hour: 19, minute: 0, weekday: 1), matchingPolicy: .nextTime) {
            out.append(next); cursor = next
        }
        return out
    }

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

    /// Rebuilds the next 12 notes. Safe to call on every launch.
    static func schedule() async {
        guard enabled else { return }
        await clear()
        let calendar = Calendar.current
        let center = UNUserNotificationCenter.current()
        for fire in fireDates(after: Date()) {
            let content = UNMutableNotificationContent()
            content.title = tr("Tu revisión semanal está lista")
            content.body = tr("Mira cómo te fue esta semana y qué falta por revisar.")
            content.sound = .default
            let parts = calendar.dateComponents([.year, .month, .day, .hour], from: fire)
            try? await center.add(UNNotificationRequest(identifier: "\(prefix)\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }
}
