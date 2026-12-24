import Foundation
import Testing
@testable import Cuadra

@Suite struct RecurringReviewTests {
    @Test func reviewedFindingsStayScopedToTheUser() {
        let defaults = UserDefaults(suiteName: "RecurringReviewTests-\(UUID().uuidString)")!
        RecurringReview.saveReviewed(["new-netflix"], uid: "user-a", defaults: defaults)
        #expect(RecurringReview.reviewed(uid: "user-a", defaults: defaults) == ["new-netflix"])
        #expect(RecurringReview.reviewed(uid: "user-b", defaults: defaults).isEmpty)
    }
}
