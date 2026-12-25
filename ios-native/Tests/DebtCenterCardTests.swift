import Foundation
import Testing
@testable import Cuadra

@Suite struct DebtCenterCardTests {
    @Test func snapshotPrioritizesNextDueAndHighestApr() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10))!
        let soon = Debt(id: "soon", name: "Tarjeta", debtType: "credit_card", currency: "DOP", originalCents: 100_000, currentCents: 80_000, apr: 18, minimumCents: 5_000, dueDay: 12, closingDay: 2)
        let expensive = Debt(id: "expensive", name: "Préstamo", debtType: "loan", currency: "DOP", originalCents: 200_000, currentCents: 150_000, apr: 32, minimumCents: 7_000, dueDay: 25, closingDay: nil)
        let snapshot = DebtCenterSnapshot.make(debts: [soon, expensive], now: now, calendar: calendar) { cents, _ in cents }
        #expect(snapshot.nextDueDebt?.id == "soon")
        #expect(snapshot.highestAprDebt?.id == "expensive")
        #expect(snapshot.totalMinimumCents == 12_000)
        #expect(snapshot.daysToNextDue == 2)
    }
}
