import Testing
import Foundation
@testable import Cuadra

@Suite(.serialized) @MainActor
struct ReviewInboxTests {
    @Test func confirmingAGuessSetsCategoryMarksReviewedAndLearns() async {
        let store = Store(); store.client.userId = "unit-test-inbox-1"; store.client.accessToken = "t"; store.signedIn = true; store.remote = FakeRemote()
        defer { store.signOutAll() }
        store.transactions = [Tx(id: "a", merchant: "Uber", category: "Otros gastos", accountName: "C", amountCents: -500, currency: "DOP", occurredOn: "2026-01-05", reviewed: false, tags: nil)]
        await store.confirmGuess(store.transactions[0], category: "Transporte")
        #expect(store.transactions[0].category == "Transporte")
        #expect(store.transactions[0].reviewed)
        #expect(store.corrections.entries.map(\.to) == ["Transporte"])
        #expect(store.outbox.map(\.path) == ["/rest/v1/transactions?id=in.(a)"])
    }

    @Test func indexAnswersManyRowsWithoutRescanningHistory() {
        let history = (0..<2000).map { Tx(id: "h\($0)", merchant: "Comercio \($0 % 50)", category: "C\($0 % 5)", accountName: "C", amountCents: -100, currency: "DOP", occurredOn: "2026-01-05", reviewed: true, tags: nil) }
        let index = Learner.Index(history: history)
        let start = ContinuousClock.now
        for i in 0..<500 { _ = Learner.suggestTop(index: index, merchant: "Comercio \(i % 50)", income: false) }
        #expect(ContinuousClock.now - start < .seconds(1))
        #expect(Learner.suggestTop(index: index, merchant: "Comercio 7", income: false).first?.category == "C2")
    }
}
