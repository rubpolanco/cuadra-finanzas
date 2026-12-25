import Foundation
import Testing
@testable import Cuadra

@Suite struct CashFlowCommandCenterTests {
    @Test func snapshotSummarizesNextSevenDaysWithoutChangingEvents() {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let later = calendar.date(byAdding: .day, value: 8, to: start)!
        let events = [
            CashFlowForecast.Event(id: "income", date: start, title: "Pago", cents: 1000, kind: .income),
            CashFlowForecast.Event(id: "bill", date: calendar.date(byAdding: .day, value: 2, to: start)!, title: "Luz", cents: -250, kind: .bill, isEstimate: true),
            CashFlowForecast.Event(id: "later", date: later, title: "Fuera", cents: -900, kind: .bill)
        ]
        let days = (0...8).compactMap { offset -> CashFlowForecast.Day? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            return CashFlowForecast.Day(date: date, balanceCents: 5000 - offset * 100)
        }

        let snapshot = CashFlowCommandSnapshot.make(events: events, days: days, from: start, calendar: calendar)

        #expect(snapshot.nextEvent?.id == "income")
        #expect(snapshot.sevenDayNetCents == 750)
        #expect(snapshot.estimatedCount == 1)
        #expect(snapshot.sevenDayLowest?.balanceCents == 4300)
    }
}
