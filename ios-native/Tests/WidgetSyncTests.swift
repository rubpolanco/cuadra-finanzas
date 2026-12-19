import Testing
import Foundation
@testable import Cuadra

/// Synthetic data only.
@Suite(.serialized) @MainActor
struct WidgetSyncTests {
    private let id: Aggregates.Convert = { amount, _ in amount }
    private func item(_ name: String, next: String, type: String = "expense", freq: String = "monthly") -> RecurringItem {
        RecurringItem(id: name, name: name, amountCents: 100_000, currency: "DOP", category: "Servicios", accountId: nil, type: type, frequency: freq, nextOn: next, active: true)
    }
    private func bill(_ today: String, _ items: [RecurringItem], debts: [Debt] = []) -> WidgetSync.Bill? {
        WidgetSync.nextBill(now: Fmt.day.date(from: today)!, recurring: items, debts: debts, convert: id)
    }

    @Test func picksTheEarliestPaymentFromToday() throws {
        let found = try #require(bill("2026-05-10", [item("Internet", next: "2026-05-15"), item("Rent", next: "2026-05-12")]))
        #expect(found.title == "Rent")
    }
    @Test func incomeIsNotABill() throws {
        let found = try #require(bill("2026-05-10", [item("Salary", next: "2026-05-11", type: "income"), item("Internet", next: "2026-05-15")]))
        #expect(found.title == "Internet")
    }
    @Test func aPaymentDueTodayCounts() throws {
        let found = try #require(bill("2026-05-15", [item("Internet", next: "2026-05-15")]))
        #expect(found.title == "Internet")
    }
    @Test func rollsIntoNextMonthWhenThisMonthIsDone() throws {
        let found = try #require(bill("2026-05-20", [item("Internet", next: "2026-05-15")]))
        #expect(Fmt.day.string(from: found.date) == "2026-06-15")
    }
    @Test func debtDueDayIsABill() throws {
        let debt = Debt(id: "d", name: "Visa", debtType: "credit_card", currency: "DOP", originalCents: 100, currentCents: 100, apr: 30, minimumCents: 5_000, dueDay: 20, closingDay: nil)
        let found = try #require(bill("2026-05-10", [], debts: [debt]))
        #expect(found.title == "Visa")
        #expect(found.amount == 50)
    }
    @Test func nothingDueGivesNil() {
        #expect(bill("2026-05-10", []) == nil)
    }
    @Test func snapshotSurvivesEncoding() throws {
        let snapshot = WidgetSnapshot(updated: Date(timeIntervalSince1970: 100), hidden: true, available: 1_500.5, spent: 300, income: 900, currency: "DOP", nextBillTitle: "Rent", nextBillAmount: 28_000, nextBillDate: Date(timeIntervalSince1970: 200))
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(decoded == snapshot)
    }
    @Test func defaultGroupIsAlwaysATrial() {
        #expect(WidgetSnapshot.groupCandidates.contains("group.com.techconnectdr.cuadra"))
    }
}

@Suite struct WidgetHiddenTests {
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "hidden-\(UUID().uuidString)")! }

    @Test func shownByDefault() { #expect(WidgetSync.isHidden(defaults()) == false) }

    @Test func hiddenInPrivateMode() {
        let d = defaults(); d.set(true, forKey: "cuadra.private")
        #expect(WidgetSync.isHidden(d))
    }

    @Test func hiddenWhenFaceIDLockIsOn() {
        let d = defaults(); d.set(true, forKey: "cuadra.lock")
        #expect(WidgetSync.isHidden(d))
    }
}
