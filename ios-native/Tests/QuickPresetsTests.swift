import Foundation
import Testing
@testable import Cuadra

struct QuickPresetsTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private let now = Calendar(identifier: .gregorian).date(from: DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2026, month: 12, day: 20))!
    private func tx(_ m: String, _ cents: Int, _ day: String, cat: String = "Comida", cur: String = Money.base) -> Tx {
        Tx(id: nil, merchant: m, category: cat, accountName: "a", amountCents: cents, currency: cur, occurredOn: day, reviewed: true, tags: nil)
    }
    private func pick(_ txs: [Tx]) -> [QuickPreset] { QuickPresets.select(txs, now: now, calendar: cal) }

    @Test func repeatedExpensesRankedByCount() {
        let r = pick([tx("Cafe", -15_000, "2026-12-01"), tx("Cafe", -15_000, "2026-12-05"), tx("Cafe", -15_000, "2026-12-09"),
                      tx("Bus", -5_000, "2026-12-02"), tx("Bus", -5_000, "2026-12-03")])
        #expect(r.map(\.merchant) == ["Cafe", "Bus"])
        #expect(r[0].cents == 15_000)
        #expect(r[0].currency == Money.base)
    }
    @Test func oneOffsIncomeOldAndForeignAreIgnored() {
        let r = pick([tx("Once", -100, "2026-12-01"),
                      tx("Pay", 100, "2026-12-01"), tx("Pay", 100, "2026-12-02"),
                      tx("Old", -100, "2026-10-01"), tx("Old", -100, "2026-10-02"),
                      tx("Usd", -100, "2026-12-01", cur: "ZZZ"), tx("Usd", -100, "2026-12-02", cur: "ZZZ")])
        #expect(r.isEmpty)
    }
    @Test func sameMerchantDifferentAmountsAreSeparateAndLimitIsThree() {
        var txs: [Tx] = []
        for m in ["A", "B", "C", "D"] { txs += [tx(m, -100, "2026-12-01"), tx(m, -100, "2026-12-02")] }
        #expect(pick(txs).count == 3)
        #expect(pick([tx("A", -100, "2026-12-01"), tx("A", -200, "2026-12-02")]).isEmpty)
    }
    @Test func tieGoesToMostRecentThenName() {
        let r = pick([tx("B", -100, "2026-12-05"), tx("B", -100, "2026-12-06"), tx("A", -100, "2026-12-01"), tx("A", -100, "2026-12-02")])
        #expect(r.map(\.merchant) == ["B", "A"])
    }
}

struct PendingExpensesTests {
    private func suite() -> UserDefaults { let name = "test.pending.\(UUID().uuidString)"; let d = UserDefaults(suiteName: name)!; d.removePersistentDomain(forName: name); return d }
    private func item(_ id: String, _ cents: Int = 100) -> PendingExpense { PendingExpense(id: id, merchant: "Cafe", cents: cents, category: "Comida", currency: "DOP", date: "2026-12-20") }

    @Test func drainReturnsAndClears() {
        let d = suite()
        PendingExpenses.append(item("a"), to: d); PendingExpenses.append(item("b"), to: d)
        #expect(PendingExpenses.drain(d).map(\.id) == ["a", "b"])
        #expect(PendingExpenses.drain(d).isEmpty)
    }
    @Test func repeatedIdIsSkippedEvenInALaterBatch() {
        let d = suite()
        PendingExpenses.append(item("a"), to: d); PendingExpenses.append(item("a"), to: d)
        #expect(PendingExpenses.drain(d).count == 1)
        PendingExpenses.append(item("a"), to: d); PendingExpenses.append(item("c"), to: d)
        #expect(PendingExpenses.drain(d).map(\.id) == ["c"])
    }
    @Test func nonPositiveAmountsAreDropped() {
        let d = suite()
        PendingExpenses.append(item("z", 0), to: d)
        #expect(PendingExpenses.drain(d).isEmpty)
    }
}
