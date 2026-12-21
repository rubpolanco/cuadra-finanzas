import Foundation

/// How fast a goal is filling and when it would finish at that pace.
/// Contributions are logged on this phone only, as a small preference, because goals keep just their current total.
enum GoalPace {
    struct Entry: Codable, Equatable { let day: Date; let cents: Int }

    enum Outlook: Equatable {
        case onTrack(finish: Date)
        case late(finish: Date, days: Int)
        case noDeadline(finish: Date)
    }

    static let windowDays = 90
    private static let daysPerMonth = 30.4375

    /// Cents saved per month over the last 90 days. Nil until two contributions at least two weeks apart exist.
    static func monthlyPaceCents(_ entries: [Entry], now: Date, calendar: Calendar = .current) -> Double? {
        let recent = entries.filter { $0.cents > 0 && $0.day <= now && days(from: $0.day, to: now, calendar) <= windowDays }.sorted { $0.day < $1.day }
        guard let first = recent.first, let last = recent.last, days(from: first.day, to: last.day, calendar) >= 14 else { return nil }
        // Idle time since the last contribution counts, so a stalled goal slows its own projection.
        let span = Double(max(days(from: first.day, to: now, calendar), 30))
        return Double(recent.reduce(0) { $0 + $1.cents }) / span * daysPerMonth
    }

    static func outlook(for goal: Goal, entries: [Entry], now: Date, calendar: Calendar = .current) -> Outlook? {
        let remaining = goal.targetCents - goal.currentCents
        guard remaining > 0, let pace = monthlyPaceCents(entries, now: now, calendar: calendar), pace > 0,
              let finish = calendar.date(byAdding: .day, value: Int((Double(remaining) / pace * daysPerMonth).rounded(.up)), to: now) else { return nil }
        guard let text = goal.deadline, let deadline = Fmt.day.date(from: text) else { return .noDeadline(finish: finish) }
        let late = days(from: deadline, to: finish, calendar)
        return late > 0 ? .late(finish: finish, days: late) : .onTrack(finish: finish)
    }

    private static func days(from: Date, to: Date, _ calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0
    }
}

/// Contributions per goal, kept 120 days.
enum GoalPaceLog {
    private static let key = "cuadra.goalPace"

    static func record(goalId: String, cents: Int, day: Date = Date(), defaults: UserDefaults = .standard) {
        guard cents > 0, !goalId.isEmpty else { return }
        var all = load(defaults)
        all[goalId, default: []].append(GoalPace.Entry(day: day, cents: cents))
        let cutoff = day.addingTimeInterval(-120 * 86_400)
        all = all.mapValues { $0.filter { $0.day >= cutoff } }.filter { !$0.value.isEmpty }
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: key) }
    }

    static func entries(goalId: String, defaults: UserDefaults = .standard) -> [GoalPace.Entry] { load(defaults)[goalId] ?? [] }

    static func clear(defaults: UserDefaults = .standard) { defaults.removeObject(forKey: key) }

    private static func load(_ defaults: UserDefaults) -> [String: [GoalPace.Entry]] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: [GoalPace.Entry]].self, from: $0) } ?? [:]
    }
}
