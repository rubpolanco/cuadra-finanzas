import Foundation
import UserNotifications

/// Which screen a tapped reminder opens. Pure, so the id prefixes can be tested.
enum NotificationRoute {
    static func sheet(forIdentifier id: String) -> ShellSheet? {
        if id.hasPrefix("cuadra-review.") { return .review }
        if id.hasPrefix("cuadra-summary.") { return .summary }
        if id.hasPrefix("cuadra-cash.") { return .cashFlow }
        if id.hasPrefix(UnusualNotice.prefix) { return .unusual }
        if id.hasPrefix(PaycheckNotice.prefix) { return .paycheck }
        return nil
    }
}

/// Holds a tapped reminder's screen until the shell can show it, like QuickAddRouter.
@MainActor
final class NotificationRouter: ObservableObject {
    static let shared = NotificationRouter()
    @Published var pending: ShellSheet?
}

extension ForegroundPresenter {
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let sheet = NotificationRoute.sheet(forIdentifier: response.notification.request.identifier) else { return }
        await MainActor.run { NotificationRouter.shared.pending = sheet }
    }
}
