import Testing
@testable import Cuadra

struct NotificationRouteTests {
    @Test func reviewAndSummaryPrefixes() {
        #expect(NotificationRoute.sheet(forIdentifier: "cuadra-review.2026-12-27") == .review)
        #expect(NotificationRoute.sheet(forIdentifier: "cuadra-summary.2027-1") == .summary)
    }
    @Test func otherNotesOpenNothing() {
        #expect(NotificationRoute.sheet(forIdentifier: "cuadra-bill.1") == nil)
        #expect(NotificationRoute.sheet(forIdentifier: "") == nil)
        #expect(NotificationRoute.sheet(forIdentifier: "review.cuadra-review.") == nil)
    }
}
