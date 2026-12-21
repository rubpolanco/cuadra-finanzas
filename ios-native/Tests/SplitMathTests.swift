import Testing
import Foundation
@testable import Cuadra

private func splitTx(_ cents: Int = -100000, splits: [Split]? = nil) -> Tx {
    Tx(id: "s1", merchant: "Super", category: "Hogar", accountName: "Test", amountCents: cents, currency: "DOP", occurredOn: "2026-01-05", reviewed: true, tags: nil, splits: splits)
}

struct SplitMathTests {
    @Test func evenSplitGivesRemainderToFirstParts() {
        #expect(SplitMath.evenSplit(totalCents: 1000, ways: 3) == [334, 333, 333])
        #expect(SplitMath.evenSplit(totalCents: 1001, ways: 2) == [501, 500])
        #expect(SplitMath.evenSplit(totalCents: 2, ways: 5) == [1, 1, 0, 0, 0])
        #expect(SplitMath.evenSplit(totalCents: 1000, ways: 0).isEmpty)
        for ways in 1...12 { #expect(SplitMath.evenSplit(totalCents: 99991, ways: ways).reduce(0, +) == 99991) }
    }

    @Test func validateNeedsExactSumInCents() {
        #expect(SplitMath.validate(totalCents: 1000, parts: [600, 400]))
        #expect(SplitMath.validate(totalCents: 1000, parts: [334, 333, 333]))
        #expect(!SplitMath.validate(totalCents: 1000, parts: [600, 399]))
        #expect(!SplitMath.validate(totalCents: 1000, parts: [600, 401]))
        #expect(!SplitMath.validate(totalCents: 1000, parts: [1000]))
        #expect(!SplitMath.validate(totalCents: 1000, parts: [1000, 0]))
        #expect(!SplitMath.validate(totalCents: 1000, parts: [1200, -200]))
        #expect(!SplitMath.validate(totalCents: 0, parts: [0, 0]))
        #expect(!SplitMath.validate(totalCents: 13, parts: Array(repeating: 1, count: 13)))
    }

    @Test func typedDecimalsThatAreNotExactInDoubleStillValidate() {
        // 0.1 + 0.2 != 0.3 in Double; in cents it is exact.
        let parts = ["0.10", "0,20"].compactMap { SplitMath.cents(fromText: $0) }
        #expect(parts == [10, 20])
        #expect(SplitMath.validate(totalCents: 30, parts: parts))
        #expect(SplitMath.cents(fromText: "") == nil)
        #expect(SplitMath.cents(fromText: "abc") == nil)
    }

    @Test func remainingIsSignedCents() {
        #expect(SplitMath.remaining(totalCents: 1000, parts: [600]) == 400)
        #expect(SplitMath.remaining(totalCents: 1000, parts: [600, 500]) == -100)
        #expect(SplitMath.remaining(totalCents: 1000, parts: []) == 1000)
    }

    @Test func storedFormRoundTripsThroughTxParts() {
        let splits = SplitMath.splits(categories: ["Alimentación", "Hogar", "Salud"], cents: [3333, 3333, 3334])
        let tx = splitTx(-10000, splits: splits)
        let parts = TxParts.parts(tx)
        #expect(parts.map(\.cents) == [3333, 3333, 3334])
        #expect(parts.map(\.category) == ["Alimentación", "Hogar", "Salud"])
    }

    @Test func oldSplitJSONStillDecodes() throws {
        let json = #"{"id":"x","merchant":"M","category":"C","account_name":"A","amount_cents":-1000,"currency":"DOP","occurred_on":"2026-02-03","reviewed":true,"splits":[{"category":"A","amount":6},{"category":"B","amount":4.0}]}"#
        let tx = try JSONDecoder().decode(Tx.self, from: Data(json.utf8))
        #expect(TxParts.parts(tx).map(\.cents) == [600, 400])
    }

    /// Was the KNOWN DEFECT test (oldScreensStillCountASplitFullyInItsCategory): a split now counts by part in the category
    /// dimension, and the total spent stays the whole transaction.
    @Test func screensCountASplitByPartInEachCategory() {
        let tx = splitTx(-100000, splits: SplitMath.splits(categories: ["Alimentación", "Hogar"], cents: [60000, 40000]))
        let byCategory = Aggregates.spentByCategory([tx]) { amount, _ in amount }
        #expect(byCategory.map(\.name) == ["Alimentación", "Hogar"])
        #expect(byCategory.map(\.value) == [600, 400])
        #expect(Aggregates.spent(in: ["Alimentación"], monthPrefix: "2026-01", [tx]) { amount, _ in amount } == 600)
        #expect(Aggregates.spent(in: ["Hogar"], monthPrefix: "2026-01", [tx]) { amount, _ in amount } == 400)
        #expect(Aggregates.totals([tx]) { amount, _ in amount }.spent == 1000)
    }

    @Test func splitPartsConvertPerPartAndKeepTheConvertedTotal() {
        let tx = splitTx(-3, splits: SplitMath.splits(categories: ["A", "B", "C"], cents: [1, 1, 1]))
        let parts = Aggregates.splitParts(tx) { Cents.convert($0, rate: 0.5) }
        #expect(parts?.map(\.cents) == [0, 1, 1])
        #expect(parts?.reduce(0) { $0 + $1.cents } == Cents.convert(3, rate: 0.5))
    }

    @Test func splitsThatDoNotAddUpStayWholeInTheTransactionCategory() {
        let tx = splitTx(-100000, splits: [Split(category: "Alimentación", amount: 600), Split(category: "Salud", amount: 300)])
        #expect(Aggregates.splitParts(tx) { $0 } == nil)
        #expect(Aggregates.spentByCategory([tx]) { amount, _ in amount }.map(\.name) == ["Hogar"])
    }

    @Test func totalsMatchingCountOnlyTheMatchingParts() {
        let tx = splitTx(-100000, splits: SplitMath.splits(categories: ["Alimentación", "Hogar"], cents: [60000, 40000]))
        let food = Aggregates.totals([tx], matching: { $0 == "Alimentación" }) { amount, _ in amount }
        #expect(food.spent == 600)
    }

    @Test func askAnswersUseTheSameParts() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        var d = AskData()
        d.transactions = [splitTx(-100000, splits: SplitMath.splits(categories: ["Alimentación", "Hogar"], cents: [60000, 40000]))]
        d.now = cal.date(from: DateComponents(year: 2026, month: 1, day: 20, hour: 12)) ?? Date()
        d.calendar = cal
        d.budgets = [BudgetRow(category: "Hogar", plannedCents: 50000)]
        let month = AskMath.range(.thisMonth, now: d.now, calendar: cal)!
        let rows = AskMath.rows(d, month)
        #expect(AskMath.spentCents(rows, d) == 100000)
        #expect(AskMath.ranked(rows, by: \.category, d).map(\.cents) == [60000, 40000])
        let food = AskMath.rows(d, month, category: "Alimentación")
        #expect(food.count == 1)
        #expect(AskMath.netSpentCents(food, d, in: AskMath.categoryNames("Alimentación")) == 60000)
        #expect(AskMath.budget(d)?.first?.spentCents == 40000)
        #expect(AskMath.compare(.thisMonth, category: "Alimentación", d)?.current == 60000)
    }

    @MainActor @Test func chatSpendingFiltersByPart() {
        let now = Fmt.day.date(from: "2026-01-20")!
        let tx = splitTx(-100000, splits: SplitMath.splits(categories: ["Alimentación", "Hogar"], cents: [60000, 40000]))
        let chat = ChatData(transactions: [tx], accounts: [], budgets: [], recurring: [], debts: [], now: now) { amount, _ in amount }
        let food = chat.spending(period: "month", category: "alimentación")
        #expect(food.spent == 600)
        #expect(food.top.count == 1)
        #expect(chat.spending(period: "month", category: "").spent == 1000)
        #expect(chat.spending(period: "month", category: "").top.count == 2)
    }
}

@Suite(.serialized) @MainActor
struct SplitStoreTests {
    private func makeStore(_ uid: String, _ txs: [Tx]) -> Store {
        let store = Store()
        store.client.userId = uid
        store.client.accessToken = "unit-test-token"
        store.signedIn = true
        store.remote = FakeRemote()
        store.transactions = txs
        return store
    }

    @Test func savingValidPartsStoresThemAndQueuesOnePatch() async {
        let store = makeStore("unit-test-split-1", [splitTx()])
        defer { store.signOutAll() }
        let list = SplitMath.splits(categories: ["Alimentación", "Hogar", "Salud"], cents: [50000, 30000, 20000])
        #expect(await store.setSplits(store.transactions[0], to: list))
        #expect(store.transactions[0].splits == list)
        #expect(store.outbox.count == 1)
        #expect(store.outbox[0].method == "PATCH")
        #expect(store.outbox[0].path == "/rest/v1/transactions?id=eq.s1")
        let body = store.outbox[0].body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        #expect((body?["splits"] as? [[String: Any]])?.count == 3)
    }

    @Test func partsThatMissTheTotalAreRefusedAndChangeNothing() async {
        let store = makeStore("unit-test-split-2", [splitTx()])
        defer { store.signOutAll() }
        let bad = SplitMath.splits(categories: ["Alimentación", "Hogar"], cents: [50000, 49999])
        #expect(await store.setSplits(store.transactions[0], to: bad) == false)
        #expect(store.transactions[0].splits == nil)
        #expect(store.outbox.isEmpty)
    }

    @Test func emptyListRemovesTheDivision() async {
        let list = SplitMath.splits(categories: ["A", "B"], cents: [60000, 40000])
        let store = makeStore("unit-test-split-3", [splitTx(splits: list)])
        defer { store.signOutAll() }
        #expect(await store.setSplits(store.transactions[0], to: []))
        #expect(store.transactions[0].splits == nil)
    }

    @Test func editingAfterDividingKeepsTheNewParts() async {
        let store = makeStore("unit-test-split-4", [splitTx()])
        defer { store.signOutAll() }
        let stale = store.transactions[0]
        let list = SplitMath.splits(categories: ["A", "B"], cents: [60000, 40000])
        await store.setSplits(stale, to: list)
        await store.editTransaction(stale, merchant: "Super", cents: -100000, category: "Hogar", account: "Test", date: "2026-01-05", tags: [], reviewed: true)
        #expect(store.transactions[0].splits == list)
    }
}
