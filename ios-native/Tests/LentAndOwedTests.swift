import Foundation
import Testing
@testable import Cuadra

struct LentAndOwedTests {
    private func loan(_ id: String, _ who: String = "Ana", _ dir: String = "lent", _ cents: Int = 10_000, cur: String = "DOP", status: String = "open", date: String = "2026-12-01", due: String? = nil) -> Loan {
        Loan(id: id, counterparty: who, direction: dir, amountCents: cents, currency: cur, date: date, dueOn: due, note: nil, status: status)
    }
    private func rep(_ loanId: String, _ cents: Int) -> LoanRepayment { LoanRepayment(id: UUID().uuidString, loanId: loanId, amountCents: cents, date: "2026-12-05") }
    private let same: Aggregates.Convert = { amount, _ in amount }

    @Test func isEnabled() { #expect(LentAndOwed.enabled) }

    @Test func remainingSubtractsRepaymentsAndNeverGoesNegative() {
        let l = loan("a")
        #expect(LentAndOwed.remainingCents(l, [rep("a", 2_500), rep("a", 1_000), rep("b", 9_999)]) == 6_500)
        #expect(LentAndOwed.remainingCents(l, [rep("a", 99_999)]) == 0)
        #expect(LentAndOwed.remainingCents(l, []) == 10_000)
    }
    @Test func openMeansStatusOpenAndSomethingLeft() {
        #expect(LentAndOwed.isOpen(loan("a"), []))
        #expect(!LentAndOwed.isOpen(loan("a", status: "settled"), []))
        #expect(!LentAndOwed.isOpen(loan("a"), [rep("a", 10_000)]))
    }
    @Test func repaymentAboveRemainingIsClamped() {
        #expect(LentAndOwed.appliedCents(5_000, remaining: 3_000) == 3_000)
        #expect(LentAndOwed.appliedCents(2_000, remaining: 3_000) == 2_000)
        #expect(LentAndOwed.appliedCents(-5, remaining: 3_000) == 0)
    }
    @Test func repaymentDateCannotPredateLoan() {
        let l = loan("a", date: "2026-12-10")
        #expect(!LentAndOwed.repaymentDateIsValid(l, date: "2026-12-09"))
        #expect(LentAndOwed.repaymentDateIsValid(l, date: "2026-12-10"))
        #expect(LentAndOwed.repaymentDateIsValid(l, date: "2026-12-11"))
    }
    @Test func groupsByPersonIgnoringCaseWithTotalsPerDirection() {
        let loans = [loan("a", "Ana", "lent", 10_000), loan("b", " ana ", "owed", 4_000), loan("c", "Luis", "lent", 30_000), loan("d", "Zoe", "lent", 500, status: "settled")]
        let g = LentAndOwed.groups(loans, [rep("a", 2_000)], convert: same)
        #expect(g.map(\.person) == ["Luis", "Ana"])
        #expect(g[1].lentCents == 8_000)
        #expect(g[1].owedCents == 4_000)
        #expect(LentAndOwed.totals(g) == .init(lentCents: 38_000, owedCents: 4_000))
    }
    @Test func totalsConvertToBaseCentsPerLoan() {
        let rate: Aggregates.Convert = { amount, cur in cur == "USD" ? amount * 60 : amount }
        let g = LentAndOwed.groups([loan("a", "Ana", "lent", 1_050, cur: "USD"), loan("b", "Ana", "lent", 1_000)], [], convert: rate)
        #expect(g[0].lentCents == 63_000 + 1_000)
    }
    @Test func fullyRepaidLoansLeaveTheList() {
        #expect(LentAndOwed.groups([loan("a")], [rep("a", 10_000)], convert: same).isEmpty)
    }
    @Test func validation() {
        #expect(LentAndOwed.problem(counterparty: " ", direction: "lent", cents: 1, date: "2026-12-01", dueOn: nil) == .noName)
        #expect(LentAndOwed.problem(counterparty: "A", direction: "lent", cents: 0, date: "2026-12-01", dueOn: nil) == .notPositive)
        #expect(LentAndOwed.problem(counterparty: "A", direction: "x", cents: 1, date: "2026-12-01", dueOn: nil) == .badDirection)
        #expect(LentAndOwed.problem(counterparty: "A", direction: "owed", cents: 1, date: "2026-12-05", dueOn: "2026-12-01") == .dueBeforeLoan)
        #expect(LentAndOwed.problem(counterparty: "A", direction: "owed", cents: 1, date: "2026-12-05", dueOn: "") == nil)
        #expect(LentAndOwed.problem(counterparty: "A", direction: "owed", cents: 1, date: "2026-12-05", dueOn: "2026-12-05") == nil)
    }
    @Test func reminderIsNineAmOnTheDueDayAndNotInThePast() {
        let cal = Calendar.current
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12))!
        let fire = LentAndOwed.reminderDate(dueOn: "2026-12-25", now: now, calendar: cal)
        #expect(fire == cal.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 9)))
        #expect(LentAndOwed.reminderDate(dueOn: "2026-12-20", now: now, calendar: cal) == nil)
        #expect(LentAndOwed.reminderDate(dueOn: nil, now: now, calendar: cal) == nil)
        #expect(LentAndOwed.reminderDate(dueOn: "garbage", now: now, calendar: cal) == nil)
    }
    @Test func loanDecodesServerRows() throws {
        let json = #"{"id":"x","counterparty":"Ana","direction":"lent","amount_cents":500,"currency":"DOP","loan_date":"2026-12-01","due_on":null,"note":null,"status":"open"}"#
        let l = try JSONDecoder().decode(Loan.self, from: Data(json.utf8))
        #expect(l.amountCents == 500 && l.dueOn == nil && l.isLent)
    }
}

/// While the flag is off no store method may add a row or queue a write.
@MainActor @Suite struct LentAndOwedStoreOffTests {
    @Test func storeMethodsDoNothingWhileOff() async {
        // Only meaningful while the flag is off; with it on the store methods are exercised elsewhere.
        guard !LentAndOwed.enabled else { return }
        let store = Store()
        store.loans = []; store.loanRepayments = []
        let before = store.pendingCount
        let added = await store.addLoan(counterparty: "Ana", direction: "lent", amountCents: 1_000, currency: "DOP", date: "2026-12-01", dueOn: nil, note: nil)
        #expect(added == false && store.loans.isEmpty && store.pendingCount == before)
        let loan = Loan(id: "l1", counterparty: "Ana", direction: "lent", amountCents: 1_000, currency: "DOP", date: "2026-12-01", dueOn: nil, note: nil, status: "open")
        store.loans = [loan]
        #expect(await store.recordLoanRepayment(loan, cents: 500, date: "2026-12-02") == false)
        await store.markLoanSettled(loan)
        #expect(store.loans[0].status == "open" && store.loanRepayments.isEmpty && store.pendingCount == before)
    }
}
