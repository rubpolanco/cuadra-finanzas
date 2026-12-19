import Foundation

/// Round-up savings: each expense is rounded up to the next whole peso and the difference goes to one goal. All values are cents.
enum RoundUp {
    static let onKey = "cuadra.roundup.on"
    static let goalKey = "cuadra.roundup.goal"

    /// Cents needed to reach the next whole unit (100 cents). A whole-peso expense saves nothing.
    static func amount(expenseCents: Int) -> Int {
        let remainder = abs(expenseCents) % 100
        return remainder == 0 ? 0 : 100 - remainder
    }

    /// The round-up limited to what the goal still needs.
    static func capped(_ cents: Int, current: Int, target: Int) -> Int {
        min(cents, max(0, target - current))
    }
}
