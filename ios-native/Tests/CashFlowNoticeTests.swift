import Foundation
import Testing
@testable import Cuadra

struct CashFlowNoticeTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }

    @Test func noCrossingNoNote() {
        #expect(CashFlowNotice.plan(firstLowDate: nil, now: at(2027, 1, 10), notified: nil, calendar: cal) == nil)
    }
    @Test func firesAtNineTheDayBefore() {
        let p = CashFlowNotice.plan(firstLowDate: at(2027, 1, 20), now: at(2027, 1, 10), notified: nil, calendar: cal)
        #expect(p?.id == "cuadra-cash.2027-01-20" && p?.fire == at(2027, 1, 19, 9))
    }
    @Test func sameCrossingDateIsAnnouncedOnce() {
        #expect(CashFlowNotice.plan(firstLowDate: at(2027, 1, 20), now: at(2027, 1, 10), notified: "2027-01-20", calendar: cal) == nil)
        #expect(CashFlowNotice.plan(firstLowDate: at(2027, 1, 22), now: at(2027, 1, 10), notified: "2027-01-20", calendar: cal) != nil)
    }
    @Test func closeCrossingFiresInAMinute() {
        let now = at(2027, 1, 10, 15)
        #expect(CashFlowNotice.plan(firstLowDate: at(2027, 1, 10), now: now, notified: nil, calendar: cal)?.fire == now.addingTimeInterval(60))
    }
}
