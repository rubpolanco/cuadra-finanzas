import Foundation

/// Detects a run that ended without the app going to the background: a crash, a trap or a memory kill.
/// MetricKit reports crashes only for some installs and a day later, this flag works for every build.
struct CrashSentinel {
    let defaults: UserDefaults
    private let key = "cuadra.running"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Call at launch. True when the previous run never called `end()`.
    func begin() -> Bool {
        let unclean = defaults.bool(forKey: key)
        defaults.set(true, forKey: key)
        return unclean
    }

    func resume() { defaults.set(true, forKey: key) }
    func end() { defaults.set(false, forKey: key) }
}
