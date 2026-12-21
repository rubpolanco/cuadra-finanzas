import Foundation
import Testing
@testable import Cuadra

/// Synthetic data only.
@Suite struct GoalPaceTests {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func date(_ text: String) -> Date { let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone; f.dateFormat = "yyyy-MM-dd"; return f.date(from: text)! }
    private func goal(current: Int, target: Int, deadline: String?) -> Goal {
        Goal(id: "g", name: "Viaje", targetCents: target, currentCents: current, currency: "DOP", deadline: deadline)
    }

    @Test func noPaceWithOneContribution() {
        #expect(GoalPace.monthlyPaceCents([.init(day: date("2026-12-01"), cents: 10_000)], now: date("2026-12-19"), calendar: calendar) == nil)
    }

    @Test func noPaceWhenContributionsAreDaysApart() {
        let entries = [GoalPace.Entry(day: date("2026-12-10"), cents: 10_000), .init(day: date("2026-12-14"), cents: 10_000)]
        #expect(GoalPace.monthlyPaceCents(entries, now: date("2026-12-19"), calendar: calendar) == nil)
    }

    @Test func onlyTheLastNinetyDaysCountTowardThePace() throws {
        let entries = [GoalPace.Entry(day: date("2026-09-19"), cents: 100_000), .init(day: date("2026-10-19"), cents: 100_000), .init(day: date("2026-11-19"), cents: 100_000)]
        let pace = try #require(GoalPace.monthlyPaceCents(entries, now: date("2026-12-19"), calendar: calendar))
        #expect(abs(pace - 200_000.0 / 61 * 30.4375) < 1)
    }

    @Test func oldContributionsFallOutOfTheWindow() {
        let entries = [GoalPace.Entry(day: date("2026-05-01"), cents: 500_000), .init(day: date("2026-06-01"), cents: 500_000)]
        #expect(GoalPace.monthlyPaceCents(entries, now: date("2026-12-19"), calendar: calendar) == nil)
    }

    private var steady: [GoalPace.Entry] { [.init(day: date("2026-11-19"), cents: 100_000), .init(day: date("2026-12-04"), cents: 100_000)] }

    @Test func onTrackWhenTheProjectedFinishIsBeforeTheDeadline() throws {
        let outlook = try #require(GoalPace.outlook(for: goal(current: 200_000, target: 400_000, deadline: "2027-12-31"), entries: steady, now: date("2026-12-19"), calendar: calendar))
        guard case .onTrack = outlook else { Issue.record("expected onTrack, got \(outlook)"); return }
    }

    @Test func lateWhenThePaceMissesTheDeadline() throws {
        let outlook = try #require(GoalPace.outlook(for: goal(current: 200_000, target: 4_000_000, deadline: "2027-03-01"), entries: steady, now: date("2026-12-19"), calendar: calendar))
        guard case .late(_, let days) = outlook else { Issue.record("expected late, got \(outlook)"); return }
        #expect(days > 0)
    }

    @Test func noDeadlineStillProjectsAFinish() throws {
        let outlook = try #require(GoalPace.outlook(for: goal(current: 200_000, target: 400_000, deadline: nil), entries: steady, now: date("2026-12-19"), calendar: calendar))
        guard case .noDeadline = outlook else { Issue.record("expected noDeadline, got \(outlook)"); return }
    }

    @Test func aFinishedGoalHasNoOutlook() {
        #expect(GoalPace.outlook(for: goal(current: 400_000, target: 400_000, deadline: nil), entries: steady, now: date("2026-12-19"), calendar: calendar) == nil)
    }

    @Test func theLogKeepsEntriesPerGoalAndDropsOldOnes() throws {
        let defaults = try #require(UserDefaults(suiteName: "GoalPaceTests-\(UUID().uuidString)"))
        let now = date("2026-12-19")
        GoalPaceLog.record(goalId: "a", cents: 100, day: now.addingTimeInterval(-200 * 86_400), defaults: defaults)
        GoalPaceLog.record(goalId: "a", cents: 200, day: now, defaults: defaults)
        GoalPaceLog.record(goalId: "b", cents: 300, day: now, defaults: defaults)
        GoalPaceLog.record(goalId: "a", cents: 0, day: now, defaults: defaults)
        #expect(GoalPaceLog.entries(goalId: "a", defaults: defaults).map(\.cents) == [200])
        #expect(GoalPaceLog.entries(goalId: "b", defaults: defaults).map(\.cents) == [300])
    }

    @Test func clearingTheLogRemovesEveryGoalsEntries() throws {
        let defaults = try #require(UserDefaults(suiteName: "GoalPaceClearTests-\(UUID().uuidString)"))
        GoalPaceLog.record(goalId: "a", cents: 200, defaults: defaults)
        GoalPaceLog.record(goalId: "b", cents: 300, defaults: defaults)
        GoalPaceLog.clear(defaults: defaults)
        #expect(GoalPaceLog.entries(goalId: "a", defaults: defaults).isEmpty)
        #expect(GoalPaceLog.entries(goalId: "b", defaults: defaults).isEmpty)
    }

    @Test @MainActor func signingOutClearsGoalPaceDataFromThePreviousSession() {
        GoalPaceLog.clear()
        GoalPaceLog.record(goalId: "previous-user-goal", cents: 200)
        let store = Store()
        store.client.userId = "unit-test-goal-pace"
        store.client.accessToken = "unit-test-token"
        store.signedIn = true
        store.signOutAll()
        #expect(GoalPaceLog.entries(goalId: "previous-user-goal").isEmpty)
    }
}
