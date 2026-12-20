import Testing
import Foundation
@testable import Cuadra

@Suite struct PendingExpenseHandoffTests {
    private func suite() -> UserDefaults { let name = "test.handoff.\(UUID().uuidString)"; let d = UserDefaults(suiteName: name)!; d.removePersistentDomain(forName: name); return d }
    private func item(_ id: String, at: Double? = nil) -> PendingExpense { PendingExpense(id: id, merchant: "Cafe", cents: 100, category: "Comida", currency: "DOP", date: "2026-12-20", at: at) }

    @Test func appendWritesOneKeyPerExpenseAndLeavesOthersAlone() {
        let d = suite()
        PendingExpenses.append(item("a", at: 1), to: d); PendingExpenses.append(item("b", at: 2), to: d)
        #expect(d.data(forKey: PendingExpenses.entryPrefix + "a") != nil && d.data(forKey: PendingExpenses.entryPrefix + "b") != nil)
        #expect(d.data(forKey: PendingExpenses.key) == nil)
        #expect(PendingExpenses.pending(d).map(\.id) == ["a", "b"])
    }

    @Test func aPartialFailureKeepsTheUnprocessedItems() {
        let d = suite()
        for (i, id) in ["a", "b", "c"].enumerated() { PendingExpenses.append(item(id, at: Double(i)), to: d) }
        let first = PendingExpenses.pending(d)
        PendingExpenses.acknowledge(first[0], d) // only the first was saved before the app stopped
        #expect(PendingExpenses.pending(d).map(\.id) == ["b", "c"])
    }

    @Test func anAcknowledgedIdIsNeverAddedAgain() {
        let d = suite()
        PendingExpenses.append(item("a", at: 1), to: d)
        PendingExpenses.acknowledge(PendingExpenses.pending(d)[0], d)
        PendingExpenses.append(item("a", at: 2), to: d)
        #expect(PendingExpenses.pending(d).isEmpty)
    }

    @Test func theOldSingleListIsMovedOnce() throws {
        let d = suite()
        d.set(try JSONEncoder().encode([item("x"), item("y")]), forKey: PendingExpenses.key)
        #expect(Set(PendingExpenses.pending(d).map(\.id)) == ["x", "y"])
        #expect(d.data(forKey: PendingExpenses.key) == nil)
        #expect(PendingExpenses.pending(d).count == 2)
    }
}
