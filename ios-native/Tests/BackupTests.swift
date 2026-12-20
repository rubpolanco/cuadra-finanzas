import Testing
import Foundation
@testable import Cuadra

@Suite struct BackupTests {
    private func sample() -> Backup {
        var b = Backup(createdAt: "2026-12-20T10:00:00Z", baseCurrency: "USD", country: "US", rates: ["EUR": 1.1], month: "2026-12", lastMonth: "2026-11")
        b.accounts = [Account(id: "a1", name: "Checking", institution: "Bank", accountType: "checking", currency: "USD", balanceCents: 125_000, lastFour: "1234", origin: "manual")]
        b.transactions = [Tx(id: "t1", merchant: "Market", category: "Alimentación", accountName: "Checking", amountCents: -4_550, currency: "USD", occurredOn: "2026-12-01", reviewed: true, tags: ["home"])]
        b.debts = [Debt(id: "d1", name: "Card", debtType: "credit_card", currency: "USD", originalCents: 100_000, currentCents: 60_000, apr: 19.9, minimumCents: 2_500, dueDay: 12, closingDay: 3)]
        b.goals = [Goal(id: "g1", name: "Trip", targetCents: 500_000, currentCents: 120_000, currency: "USD", deadline: "2027-06-01", photoUrl: "https://example.com/p.jpg")]
        b.budgets = [BudgetRow(category: "Alimentación", plannedCents: 40_000, rollover: true)]
        b.lastBudgets = [BudgetRow(category: "Alimentación", plannedCents: 35_000, rollover: false)]
        b.transfers = [Transfer(id: "x1", fromId: "a1", toId: "a2", sourceCents: 10_000, destCents: 9_000, sourceCurrency: "USD", destCurrency: "EUR", date: "2026-12-02", note: "move")]
        b.recurring = [RecurringItem(id: "r1", name: "Rent", amountCents: 90_000, currency: "USD", category: "Vivienda", accountId: "a1", type: "expense", frequency: "monthly", nextOn: "2027-01-01", active: true)]
        b.rules = [TxRule(id: "u1", merchantContains: "market", category: "Alimentación", accountName: nil, tags: nil)]
        b.payments = [DebtPayment(id: "p1", debtId: "d1", amountCents: 5_000, paidOn: "2026-12-05")]
        b.households = [Household(id: "h1", name: "Home", ownerId: "me", inviteCode: "ABC123"), Household(id: "h2", name: "Other", ownerId: "someone", inviteCode: "ZZZ999")]
        b.sharedExpenses = [SharedExpense(id: "s1", householdId: "h1", merchant: "Dinner", category: "Comida", amountCents: 6_000, date: "2026-12-03", paidBy: "me"),
                            SharedExpense(id: "s2", householdId: "h1", merchant: "Taxi", category: "Transporte", amountCents: 2_000, date: "2026-12-03", paidBy: "friend")]
        return b
    }

    @Test func roundTripKeepsEveryTable() throws {
        let original = sample()
        let data = try JSONEncoder().encode(original)
        let back = try #require(Backup.decode(data))
        #expect(back == original)
        #expect(back.count == original.count)
    }

    @Test func olderSnapshotFilesStillRestore() throws {
        let snap = Snapshot(transactions: sample().transactions, accounts: sample().accounts, debts: [], goals: [], budgets: [], transfers: [], recurring: [], rules: [], payments: nil)
        let back = try #require(Backup.decode(try JSONEncoder().encode(snap)))
        #expect(back.transactions.count == 1)
        #expect(back.accounts.count == 1)
        #expect(back.households.isEmpty)
    }

    @Test func garbageIsRejected() {
        #expect(Backup.decode(Data("{\"hello\":1}".utf8)) == nil)
    }

    @Test func hugeNumbersAndOversizedFilesAreRefused() throws {
        var big = sample()
        big.accounts[0].balanceCents = Int.max
        #expect(Backup.decode(try JSONEncoder().encode(big)) == nil)
        #expect(Backup.decode(Data(count: Backup.maxBytes + 1)) == nil)
        #expect(Backup.decode(try JSONEncoder().encode(sample())) != nil)
    }

    @Test func uploadBatchesFollowDependencyOrderAndStampRows() {
        let batches = sample().uploadBatches(uid: "me")
        let paths = batches.map(\.path)
        #expect(paths.first == "/rest/v1/financial_accounts")
        #expect(paths.firstIndex(of: "/rest/v1/debts")! < paths.firstIndex(of: "/rest/v1/debt_payments")!)
        #expect(paths.firstIndex(of: "/rest/v1/financial_accounts")! < paths.firstIndex(of: "/rest/v1/account_transfers")!)
        #expect(batches.allSatisfy { $0.rows.allSatisfy { $0["user_id"] as? String == "me" || $0["owner_id"] as? String == "me" || $0["household_id"] != nil } })
        let tx = batches.first { $0.path == "/rest/v1/transactions" }!.rows[0]
        #expect(tx["fingerprint"] as? String == "native|t1")
    }

    @Test func budgetsCarryTheirMonth() {
        let budgets = sample().uploadBatches(uid: "me").filter { $0.path == "/rest/v1/budgets" }
        #expect(budgets.count == 2)
        #expect(budgets[0].rows[0]["month"] as? String == "2026-12")
        #expect(budgets[0].rows[0]["planned_cents"] as? Int == 40_000)
        #expect(budgets[1].rows[0]["month"] as? String == "2026-11")
        #expect(budgets[1].rows[0]["planned_cents"] as? Int == 35_000)
    }

    @Test func onlyOwnGroupsAndOwnExpensesAreUploaded() {
        let batches = sample().uploadBatches(uid: "me")
        #expect(batches.first { $0.path == "/rest/v1/households" }?.rows.count == 1)
        #expect(batches.first { $0.path == "/rest/v1/households" }?.rows[0]["owner_id"] as? String == "me")
        #expect(batches.first { $0.path == "/rest/v1/shared_expenses" }?.rows.count == 1)
        #expect(batches.first { $0.path == "/rest/v1/household_members" }?.rows.count == 1)
    }

    @Test func settlementsRoundTripAndOldFilesStillDecode() throws {
        var b = sample()
        b.settlements = [Settlement(id: "m1", householdId: "h1", from: "me", to: "friend", amountCents: 3_000, date: "2026-12-10")]
        let back = try #require(Backup.decode(try JSONEncoder().encode(b)))
        #expect(back == b)
        #expect(back.count == sample().count + 1)
        // A file written before settlements existed has no key and decodes to nil.
        let old = try JSONEncoder().encode(sample())
        #expect(!String(decoding: old, as: UTF8.self).contains("settlements"))
        #expect(try #require(Backup.decode(old)).settlements == nil)
    }

    @Test func settlementsUploadOnlyWhenEnabledAndOnlyOwnPayments() {
        var b = sample()
        b.settlements = [Settlement(id: "m1", householdId: "h1", from: "me", to: "friend", amountCents: 3_000, date: "2026-12-10"),
                         Settlement(id: "m2", householdId: "h1", from: "friend", to: "me", amountCents: 500, date: "2026-12-11")]
        #expect(b.uploadBatches(uid: "me", settlementsEnabled: false).first { $0.path == "/rest/v1/household_settlements" } == nil)
        let batch = b.uploadBatches(uid: "me", settlementsEnabled: true).first { $0.path == "/rest/v1/household_settlements" }
        #expect(batch?.rows.count == 1)
        #expect(batch?.rows[0]["from_user"] as? String == "me")
        #expect(batch?.rows[0]["amount_cents"] as? Int == 3_000)
        #expect(batch?.rows[0]["user_id"] == nil)
    }

    @Test func unionReplacesSameKeyAndKeepsTheRest() {
        let merged = Backup.union([("a", 1), ("b", 2)], [("b", 9), ("c", 3)]) { $0.0 }
        #expect(merged.map(\.1) == [1, 9, 3])
    }
}

@Suite struct BackupLoanTests {
    private func base() -> Backup { Backup(createdAt: "2026-12-20T10:00:00Z", baseCurrency: "DOP", country: "DO", month: "2026-12", lastMonth: "2026-11") }
    private let loan = Loan(id: "l1", counterparty: "Ana", direction: "lent", amountCents: 5_000, currency: "DOP", date: "2026-12-01", dueOn: "2026-12-31", note: "gracias", status: "open")
    private let repayment = LoanRepayment(id: "r1", loanId: "l1", amountCents: 1_000, date: "2026-12-05")

    @Test func loansRoundTripAndOldFilesDecode() throws {
        var b = base(); b.loans = [loan]; b.loanRepayments = [repayment]
        let back = try #require(Backup.decode(try JSONEncoder().encode(b)))
        #expect(back == b)
        #expect(back.count == 2)
        let plain = try JSONEncoder().encode(base())
        #expect(!String(decoding: plain, as: UTF8.self).contains("loan"))
        #expect(try #require(Backup.decode(plain)).loans == nil)
    }
    @Test func uploadsLoansBeforeRepaymentsOnlyWhenEnabled() {
        var b = base(); b.loans = [loan]; b.loanRepayments = [repayment]
        #expect(b.uploadBatches(uid: "me", loansEnabled: false).contains { $0.path.contains("loan") } == false)
        let paths = b.uploadBatches(uid: "me", loansEnabled: true).map(\.path).filter { $0.contains("loan") }
        #expect(paths == ["/rest/v1/loans", "/rest/v1/loan_repayments"])
        let batches = b.uploadBatches(uid: "me", loansEnabled: true)
        #expect(batches.first { $0.path == "/rest/v1/loans" }?.rows[0]["user_id"] as? String == "me")
        #expect(batches.first { $0.path == "/rest/v1/loans" }?.rows[0]["loan_date"] as? String == "2026-12-01")
        #expect(batches.first { $0.path == "/rest/v1/loan_repayments" }?.rows[0]["loan_id"] as? String == "l1")
    }
    @Test func makeOmitsLoansWhenEmpty() {
        let snap = Snapshot(transactions: [], accounts: [], debts: [], goals: [], budgets: [], transfers: [], recurring: [], rules: [], payments: nil)
        #expect(Backup.make(snapshot: snap, households: [], sharedExpenses: [], base: "DOP", country: "DO", rates: [:]).loans == nil)
    }
    @Test func snapshotsFromBeforeLoansStillDecode() throws {
        let snap = Snapshot(transactions: [], accounts: [], debts: [], goals: [], budgets: [], transfers: [], recurring: [], rules: [], payments: nil)
        let back = try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(snap))
        #expect(back.loans == nil && back.loanRepayments == nil)
    }
}
