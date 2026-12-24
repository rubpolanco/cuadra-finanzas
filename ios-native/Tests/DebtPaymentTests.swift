import Testing
@testable import Cuadra

@Suite(.serialized) @MainActor
struct DebtPaymentTests {
    @Test func paymentHistoryUsesTheAppliedBalanceWhenAmountIsTooHigh() async {
        let store = Store()
        store.isDemo = true
        let debt = Debt(id: "debt", name: "Tarjeta", debtType: "credit_card", currency: "DOP", originalCents: 10_000, currentCents: 2_500, apr: 0, minimumCents: 500, dueDay: nil, closingDay: nil)
        store.debts = [debt]

        await store.payDebt(debt, amount: 100)

        #expect(store.debts.first?.currentCents == 0)
        #expect(store.debtPayments.first?.amountCents == 2_500)
    }
}
