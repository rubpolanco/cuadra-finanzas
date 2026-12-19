import Testing
import Foundation
@testable import Cuadra

/// Synthetic data only.
@Suite(.serialized) @MainActor
struct BillCalendarTests {
    private let id: Aggregates.Convert = { amount, _ in amount }
    private func item(_ name: String, next: String, freq: String, type: String = "expense", cents: Int = 100_000, active: Bool = true) -> RecurringItem {
        RecurringItem(id: name, name: name, amountCents: cents, currency: "DOP", category: "Servicios", accountId: nil, type: type, frequency: freq, nextOn: next, active: active)
    }
    private func events(_ month: String, _ items: [RecurringItem] = [], debts: [Debt] = []) -> [BillCalendar.Event] {
        BillCalendar.events(month: Fmt.day.date(from: month + "-10")!, recurring: items, debts: debts, convert: id)
    }

    @Test func monthlyItemLandsOnItsDayEachMonth() {
        let e = events("2026-07", [item("Internet", next: "2026-05-15", freq: "monthly")])
        #expect(e.map(\.day) == [15])
    }

    @Test func weeklyItemRepeatsEverySevenDays() {
        let e = events("2026-05", [item("Gym", next: "2026-05-04", freq: "weekly")])
        #expect(e.map(\.day) == [4, 11, 18, 25])
    }

    @Test func yearlyItemAppearsOnlyInItsMonth() {
        let items = [item("Seguro", next: "2026-09-12", freq: "yearly")]
        #expect(events("2026-09", items).map(\.day) == [12])
        #expect(events("2026-10", items).isEmpty)
        #expect(events("2027-09", items).map(\.day) == [12])
    }

    @Test func itemsDoNotAppearBeforeTheirNextDate() {
        #expect(events("2026-04", [item("Nuevo", next: "2026-05-15", freq: "monthly")]).isEmpty)
    }

    @Test func pausedItemsAreLeftOut() {
        #expect(events("2026-05", [item("Gym", next: "2026-05-04", freq: "weekly", active: false)]).isEmpty)
    }

    @Test func debtDueDayIsClampedToShortMonths() {
        let debt = Debt(id: "d", name: "Visa", debtType: "credit_card", currency: "DOP", originalCents: 100, currentCents: 100, apr: 30, minimumCents: 5_000, dueDay: 31, closingDay: nil)
        #expect(events("2026-02", debts: [debt]).map(\.day) == [28])
        #expect(events("2026-03", debts: [debt]).map(\.day) == [31])
    }

    @Test func paidOffDebtsAreLeftOut() {
        let debt = Debt(id: "d", name: "Visa", debtType: "credit_card", currency: "DOP", originalCents: 100, currentCents: 0, apr: 30, minimumCents: 5_000, dueDay: 5, closingDay: nil)
        #expect(events("2026-05", debts: [debt]).isEmpty)
    }

    @Test func totalsSplitOutflowsFromIncome() {
        let e = events("2026-05", [item("Internet", next: "2026-05-15", freq: "monthly", cents: 250_000), item("Sueldo", next: "2026-05-30", freq: "monthly", type: "income", cents: 9_000_000)])
        let t = BillCalendar.totals(e)
        #expect(t.out == 2_500)
        #expect(t.income == 90_000)
    }
}
