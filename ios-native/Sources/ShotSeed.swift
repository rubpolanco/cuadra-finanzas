import Foundation

extension Store {
    /// Screenshot workflow only, demo sessions: -cuadra.sharedDemo 1 and -cuadra.forceLoans 1 fill the screens that demo data leaves empty.
    /// Nothing is saved or uploaded.
    func seedForShots() {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "cuadra.sharedDemo") { seedShared() }
        if defaults.bool(forKey: "cuadra.forceLoans") { seedLoans() }
    }

    /// A two-person space where the user owes the other member, with one recorded payment.
    private func seedShared() {
        guard households.isEmpty else { return }
        let me = client.userId ?? "", other = "demo-member"
        households = [Household(id: "demo-h", name: "Casa", ownerId: me, inviteCode: "CASA-4821")]
        activeHouseholdId = "demo-h"
        householdMembers = [HouseholdMember(userId: me, role: "owner"), HouseholdMember(userId: other, role: "member")]
        let day = Fmt.day.string(from: Date())
        sharedExpenses = [
            SharedExpense(id: "demo-s1", householdId: "demo-h", merchant: "Supermercado", category: "Alimentación", amountCents: 450_000, date: day, paidBy: other),
            SharedExpense(id: "demo-s2", householdId: "demo-h", merchant: "Internet", category: "Hogar y servicios", amountCents: 250_000, date: day, paidBy: other),
            SharedExpense(id: "demo-s3", householdId: "demo-h", merchant: "Agua", category: "Hogar y servicios", amountCents: 80_000, date: day, paidBy: me),
        ]
        settlements = [Settlement(id: "demo-p1", householdId: "demo-h", from: me, to: other, amountCents: 100_000, date: day)]
    }
    private func seedLoans() {
        guard loans.isEmpty else { return }
        let day = Fmt.day.string(from: Date())
        let soon = Fmt.day.string(from: Calendar.current.date(byAdding: .day, value: 6, to: Date()) ?? Date())
        loans = [
            Loan(id: "demo-l1", counterparty: "Marcos", direction: "lent", amountCents: 1_500_000, currency: Money.base, date: day, dueOn: soon, note: "Para el alquiler", status: "open"),
            Loan(id: "demo-l2", counterparty: "Marcos", direction: "lent", amountCents: 300_000, currency: Money.base, date: day, dueOn: nil, note: nil, status: "open"),
            Loan(id: "demo-l3", counterparty: "Lucía", direction: "owed", amountCents: 800_000, currency: Money.base, date: day, dueOn: nil, note: "Cena", status: "open"),
        ]
        loanRepayments = [LoanRepayment(id: "demo-r1", loanId: "demo-l1", amountCents: 500_000, date: day)]
    }
}
