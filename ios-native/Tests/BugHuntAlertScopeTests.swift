import Testing
import Foundation
@testable import Cuadra

@Suite @MainActor
struct BudgetAlertScopeTests {
    private func suite() -> UserDefaults { let name = "test.alerts.\(UUID().uuidString)"; let d = UserDefaults(suiteName: name)!; d.removePersistentDomain(forName: name); return d }

    @Test func theOldPhoneWideStateMovesToTheFirstAccountThatReadsIt() {
        let d = suite()
        d.set(["2026-12|Alimentación": 80], forKey: "cuadra.budgetAlerts.sent")
        #expect(BudgetAlerts.loadSent(d, uid: "a") == ["2026-12|Alimentación": 80])
        #expect(d.object(forKey: "cuadra.budgetAlerts.sent") == nil)
        #expect(BudgetAlerts.loadSent(d, uid: "a") == ["2026-12|Alimentación": 80])
        #expect(BudgetAlerts.loadSent(d, uid: "b").isEmpty)
    }

    @Test func eachAccountKeepsItsOwnState() {
        let d = suite()
        d.set(["2026-12|Salud": 100], forKey: "cuadra.budgetAlerts.sent.a")
        #expect(BudgetAlerts.loadSent(d, uid: "a") == ["2026-12|Salud": 100])
        #expect(BudgetAlerts.loadSent(d, uid: "b").isEmpty)
    }
}
