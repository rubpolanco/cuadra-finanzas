import Foundation
import UserNotifications

/// A morning note on the day a loan is due. Uses the same switch as the payment reminders.
@MainActor
enum LoanReminders {
    private static let prefix = "cuadra-loan."

    static func reschedule(loans: [Loan], repayments: [LoanRepayment]) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) })
        guard LentAndOwed.enabled, Reminders.enabled else { return }
        let calendar = Calendar.current
        let hidden = WidgetSync.isHidden(UserDefaults.standard)
        for loan in loans where LentAndOwed.isOpen(loan, repayments) {
            guard let fire = LentAndOwed.reminderDate(dueOn: loan.dueOn, now: Date(), calendar: calendar), let id = loan.id else { continue }
            let content = UNMutableNotificationContent()
            content.title = tr(loan.isLent ? "Te deben un pago hoy" : "Tienes un pago pendiente hoy")
            // The lock screen shows this text, so it carries no name or amount while private mode or the Face ID lock is on.
            content.body = hidden ? "" : Reminders.detail(loan.counterparty, amount: moneyText(Double(LentAndOwed.remainingCents(loan, repayments)) / 100, currency: loan.currency), hidden: false)
            content.sound = .default
            let parts = calendar.dateComponents([.year, .month, .day, .hour], from: fire)
            try? await center.add(UNNotificationRequest(identifier: "\(prefix)\(id)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }
}
