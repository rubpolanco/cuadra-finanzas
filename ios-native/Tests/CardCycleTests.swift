import Foundation
import Testing
@testable import Cuadra

struct CardCycleTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day))! }
    private func cycle(_ close: Int, _ due: Int, _ now: Date) -> CardCycle { CardCycle.compute(closingDay: close, dueDay: due, now: now, calendar: cal)! }

    @Test func midMonth() {
        let c = cycle(24, 19, d(2026, 3, 10))
        #expect(c.nextClosing == d(2026, 3, 24))
        #expect(c.lastClosing == d(2026, 2, 24))
        #expect(c.nextDue == d(2026, 3, 19))
        #expect(c.daysToClosing == 14)
        #expect(c.daysToDue == 9)
    }
    @Test func closingTodayCountsAsZeroDays() {
        let c = cycle(10, 28, d(2026, 3, 10))
        #expect(c.daysToClosing == 0)
        #expect(c.lastClosing == d(2026, 3, 10))
        #expect(c.nextDue == d(2026, 3, 28))
    }
    @Test func closingDay31ClampsToMonthEnd() {
        #expect(cycle(31, 15, d(2026, 4, 5)).nextClosing == d(2026, 4, 30))
        #expect(cycle(31, 15, d(2026, 2, 5)).nextClosing == d(2026, 2, 28))
        #expect(cycle(31, 15, d(2026, 2, 5)).lastClosing == d(2026, 1, 31))
        #expect(cycle(31, 15, d(2026, 5, 1)).lastClosing == d(2026, 4, 30))
    }
    @Test func februaryLeapYear() {
        #expect(cycle(30, 10, d(2028, 2, 1)).nextClosing == d(2028, 2, 29))
        #expect(cycle(30, 10, d(2027, 2, 1)).nextClosing == d(2027, 2, 28))
    }
    @Test func dueBeforeClosingFallsInNextMonth() {
        let c = cycle(25, 5, d(2026, 3, 10))
        #expect(c.lastClosing == d(2026, 2, 25))
        #expect(c.nextDue == d(2026, 3, 5) || c.nextDue == d(2026, 4, 5))
        #expect(c.nextDue == d(2026, 4, 5))
        let after = cycle(25, 5, d(2026, 3, 27))
        #expect(after.nextDue == d(2026, 4, 5))
        #expect(after.daysToDue == 9)
    }
    @Test func dueDay31ClampsAndYearRolls() {
        let c = cycle(20, 31, d(2026, 12, 25))
        #expect(c.nextClosing == d(2027, 1, 20))
        #expect(c.nextDue == d(2026, 12, 31))
        #expect(cycle(20, 31, d(2026, 1, 25)).nextDue == d(2026, 1, 31))
        #expect(cycle(20, 31, d(2026, 2, 21)).nextDue == d(2026, 2, 28))
    }
    @Test func rejectsInvalidDays() {
        #expect(CardCycle.compute(closingDay: 0, dueDay: 10, now: d(2026, 1, 1), calendar: cal) == nil)
        #expect(CardCycle.compute(closingDay: 10, dueDay: 32, now: d(2026, 1, 1), calendar: cal) == nil)
    }
    @Test func interest() {
        #expect(CardCycle.monthlyInterestCents(balanceCents: 1_845_000, apr: 48) == 73_800)
        #expect(CardCycle.monthlyInterestCents(balanceCents: 100_000, apr: 0) == 0)
        #expect(CardCycle.monthlyInterestCents(balanceCents: 0, apr: 30) == 0)
        #expect(CardCycle.monthlyInterestCents(balanceCents: 1_001, apr: 18) == 15)
    }
    @Test func statementUndoesLaterActivity() {
        func tx(_ date: String, _ cents: Int) -> Tx { Tx(id: nil, merchant: "x", category: "x", accountName: "Visa", amountCents: cents, currency: "DOP", occurredOn: date, reviewed: true, tags: nil) }
        let txs = [tx("2026-03-01", -5_000), tx("2026-02-24", -9_000), tx("2026-03-05", 2_000)]
        // Cutoff 2026-02-24: the charge on the cutoff day stays in the statement.
        #expect(CardCycle.statementCents(currentCents: 100_000, transactions: txs, lastClosing: d(2026, 2, 24), calendar: cal) == 97_000)
        #expect(CardCycle.statementCents(currentCents: 1_000, transactions: [tx("2026-03-01", 5_000)], lastClosing: d(2026, 2, 24), calendar: cal) == 6_000)
        #expect(CardCycle.statementCents(currentCents: 1_000, transactions: [tx("2026-03-01", -5_000)], lastClosing: d(2026, 2, 24), calendar: cal) == 0)
    }
    @Test func cardMatchByName() {
        let t = Tx(id: nil, merchant: "x", category: "x", accountName: "Visa Platinum", amountCents: -1, currency: "DOP", occurredOn: "2026-03-01", reviewed: true, tags: nil)
        #expect(CardCycle.cardTransactions(debtName: "visa platinum", accountNames: [], transactions: [t])?.count == 1)
        #expect(CardCycle.cardTransactions(debtName: "Amex", accountNames: ["Nómina"], transactions: [t]) == nil)
        #expect(CardCycle.cardTransactions(debtName: "Amex", accountNames: ["Amex"], transactions: [t])?.isEmpty == true)
    }
}
