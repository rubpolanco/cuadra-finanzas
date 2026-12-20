import UIKit

private final class BackgroundTaskHandle {
    var id = UIBackgroundTaskIdentifier.invalid
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id); id = .invalid
    }
}

/// Asks iOS for extra time so `work` can finish after the app is backgrounded, and always gives the time back.
@MainActor
func withBackgroundTime(_ name: String, _ work: () async -> Void) async {
    let handle = BackgroundTaskHandle()
    handle.id = UIApplication.shared.beginBackgroundTask(withName: name) { handle.end() }
    await work()
    handle.end()
}
