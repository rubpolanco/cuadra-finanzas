import Foundation
import Testing
@testable import Cuadra

@Suite struct ReconciliationStateTests {
    @Test func checkedAccountsAreScopedByUserAndMonth() {
        let defaults = UserDefaults(suiteName: "ReconciliationStateTests-\(UUID().uuidString)")!
        ReconciliationState.save(["account-a"], uid: "user-a", month: "2026-12", defaults: defaults)
        #expect(ReconciliationState.load(uid: "user-a", month: "2026-12", defaults: defaults) == ["account-a"])
        #expect(ReconciliationState.load(uid: "user-a", month: "2027-01", defaults: defaults).isEmpty)
        #expect(ReconciliationState.load(uid: "user-b", month: "2026-12", defaults: defaults).isEmpty)
    }
}
