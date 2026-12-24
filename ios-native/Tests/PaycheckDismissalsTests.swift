import Foundation
import Testing
@testable import Cuadra

@Suite struct PaycheckDismissalsTests {
    @Test func dismissalsStayScopedAndCanBeCleared() {
        let defaults = UserDefaults(suiteName: "PaycheckDismissalsTests-\(UUID().uuidString)")!
        PaycheckDismissals.add("2027-01-15", uid: "user-a", defaults: defaults)
        #expect(PaycheckDismissals.dates(uid: "user-a", defaults: defaults) == ["2027-01-15"])
        #expect(PaycheckDismissals.dates(uid: "user-b", defaults: defaults).isEmpty)
        PaycheckDismissals.clear(uid: "user-a", defaults: defaults)
        #expect(PaycheckDismissals.dates(uid: "user-a", defaults: defaults).isEmpty)
    }
}
