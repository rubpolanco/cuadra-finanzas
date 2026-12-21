import Foundation
import Testing
@testable import Cuadra

@Suite struct ReminderDatesTests {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }

    @Test func fallsOnTheDayBeforeEachFirstAtNine() {
        let dates = Reminders.eveOfFirst(after: date(2026, 12, 19, 10), calendar: calendar)
        #expect(dates.count == 12)
        #expect(dates[0] == date(2026, 12, 31, 9))
        #expect(dates[1] == date(2027, 1, 31, 9))
        #expect(dates[2] == date(2027, 2, 28, 9))
    }
    @Test func skipsAReminderThatAlreadyPassed() {
        let dates = Reminders.eveOfFirst(after: date(2026, 12, 31, 10), calendar: calendar)
        #expect(dates.count == 12)
        #expect(dates[0] == date(2027, 1, 31, 9))
    }
    @Test func leapYearFebruaryEndsOnThe29th() {
        let dates = Reminders.eveOfFirst(after: date(2027, 12, 1), calendar: calendar)
        #expect(dates.contains(date(2028, 2, 29, 9)))
    }

    @Test func debtDaysAtMonthEndClampInsteadOfSkippingShortMonths() {
        let dates = Reminders.monthEndDates(day: 31, after: date(2027, 1, 30, 10), calendar: calendar)
        #expect(dates == [date(2027, 1, 31, 9), date(2027, 2, 28, 9), date(2027, 3, 31, 9), date(2027, 4, 30, 9), date(2027, 5, 31, 9), date(2027, 6, 30, 9)])
    }

    @Test func aMonthEndReminderThatPassedStartsWithTheNextMonth() {
        let dates = Reminders.monthEndDates(day: 30, after: date(2028, 2, 29, 10), months: 2, calendar: calendar)
        #expect(dates == [date(2028, 3, 30, 9), date(2028, 4, 30, 9)])
    }
}

@Suite struct ReminderTextTests {
    @Test func showsTheAmountNormally() {
        #expect(Reminders.detail("Rent", amount: "RD$28,000.00", hidden: false) == "Rent: RD$28,000.00")
    }

    @Test func leavesTheAmountOutWhenHidden() {
        let text = Reminders.detail("Rent", amount: "RD$28,000.00", hidden: true)
        #expect(text == "Rent")
        #expect(!text.contains("28"))
    }
}

@Suite @MainActor struct ReminderScheduleQueueTests {
    @Test func replacementWaitsForThePreviousOperation() async {
        let schedule = LatestReminderSchedule()
        var resume: CheckedContinuation<Void, Never>?
        var events: [String] = []
        let first = Task { @MainActor in
            await schedule.replace {
                events.append("old start")
                await withCheckedContinuation { resume = $0 }
                events.append("old end")
            }
        }
        while resume == nil { await Task.yield() }
        let second = Task { @MainActor in await schedule.replace { events.append("new") } }
        await Task.yield()
        #expect(events == ["old start"])
        resume?.resume()
        await first.value
        await second.value
        #expect(events == ["old start", "old end", "new"])
    }
}
