import Foundation

/// How long the app stays unlocked after you leave it.
enum LockGrace {
    static let key = "cuadra.lockGrace"
    /// Seconds. 0 locks as soon as the app leaves the screen.
    static let options: [Int] = [0, 60, 300]

    /// Locks unless the app was away for less than the grace time. An unknown or future departure time locks.
    static func shouldLock(leftAt: Date?, now: Date, grace: Int) -> Bool {
        guard grace > 0, let leftAt, leftAt <= now else { return true }
        return now.timeIntervalSince(leftAt) >= Double(grace)
    }
}
