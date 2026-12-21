import Foundation
import UserNotifications

/// Optional local note when a new unusual charge appears after a transaction is saved. Off by default, at most one a day,
/// and it never asks for a permission of its own beyond the toggle in Settings. No amounts while private mode or the Face ID lock is on.
@MainActor
enum UnusualNotice {
    nonisolated static let prefix = "cuadra-unusual."

    struct Plan: Equatable {
        let id: String
        let title: String
        let body: String
    }

    /// Findings not announced before and from the last few days, newest serious one first.
    /// `seen` is every such finding, so none is announced later; `plan` is nil when nothing may go out today.
    nonisolated static func plan(findings: [UnusualSpending.Finding], state: UnusualState, today: String, since: String, hidden: Bool) -> (plan: Plan?, seen: [String]) {
        guard state.notify else { return (nil, []) }
        let fresh = findings.filter { !state.notified.contains($0.id) && $0.date >= since }
        guard let top = fresh.first else { return (nil, []) }
        let seen = fresh.map(\.id)
        guard state.lastNotifiedOn != today else { return (nil, seen) }
        let body = hidden ? tr("Hay un cargo para revisar en Cuadra.") : trf("%@ por %@. Revisa si es correcto.", top.merchant, UnusualCopy.money(top.reason.amountCents))
        return (Plan(id: prefix + top.id, title: UnusualCopy.kindTitle(top.kind), body: body), seen)
    }

    private static func authorized() async -> Bool {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
    }

    /// Call after an expense is saved.
    static func check(store: Store, now: Date = Date()) async {
        guard store.unusual.notify, !store.isDemo else { return }
        let findings = await store.unusualFindings(now: now)
        let calendar = Calendar.current
        let since = Fmt.day.string(from: calendar.date(byAdding: .day, value: -2, to: now) ?? now)
        let today = Fmt.day.string(from: now)
        let result = plan(findings: findings, state: store.unusual, today: today, since: since, hidden: WidgetSync.isHidden(.standard))
        guard !result.seen.isEmpty else { return }
        store.updateUnusual { $0.markNotified(result.seen) }
        guard let plan = result.plan, await authorized() else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = ForegroundPresenter.shared
        let note = UNMutableNotificationContent()
        note.title = plan.title; note.body = plan.body; note.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: plan.id, content: note, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)))
            store.updateUnusual { $0.lastNotifiedOn = today }
        } catch { Diagnostics.shared.record("unusual_notice_failed") }
    }

    /// Turning it on asks once through the normal system prompt, and counts today's findings as already seen so old ones do not fire.
    static func toggle(_ on: Bool, store: Store) async {
        if on {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { store.updateUnusual { $0.notify = false }; return }
            let ids = await store.unusualFindings().map(\.id)
            store.updateUnusual { $0.notify = true; $0.markNotified(ids) }
        } else {
            store.updateUnusual { $0.notify = false }
            await cancelAll()
        }
    }

    static func cancel(findingIds: [String]) async {
        let ids = findingIds.map { prefix + $0 }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Also called when the data is wiped (sign out, delete account, erase local data).
    static func cancelAll() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        let delivered = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(prefix) }
        center.removeDeliveredNotifications(withIdentifiers: delivered)
    }
}
