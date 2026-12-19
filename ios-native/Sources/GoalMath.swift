import Foundation

extension Goal {
    /// What to put aside each month to arrive on the deadline. Nil without a usable future deadline, or when the goal is already met.
    func monthlyNeeded(now: Date = Date(), calendar: Calendar = .current) -> Double? {
        guard let deadline, let end = Fmt.day.date(from: deadline), end > now, targetCents > currentCents else { return nil }
        let months = calendar.dateComponents([.month], from: calendar.startOfDay(for: now), to: end).month ?? 0
        return Double(targetCents - currentCents) / 100 / Double(max(months, 1))
    }
}
