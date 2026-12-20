import Testing
import Foundation
@testable import Cuadra

@Suite(.serialized) @MainActor
struct LoadAfterSignInTests {
    @Test func aLoadThatMustWaitRunsAfterTheOneInFlightInsteadOfBeingSkipped() async {
        let remote = FakeRemote()
        remote.transactionsResult = [Tx(id: "n", merchant: "New", category: "C", accountName: "A", amountCents: -100, currency: "DOP", occurredOn: "2026-01-01", reviewed: true, tags: nil)]
        let store = Store()
        store.client.userId = "unit-test-load-wait"; store.client.accessToken = "unit-test-token"; store.signedIn = true; store.remote = remote
        defer { store.signOutAll() }
        var open = false
        remote.duringDownload = { while !open { try? await Task.sleep(nanoseconds: 10_000_000) } }
        let first = Task { await store.load() }
        // Wait for the download to actually begin; a fixed sleep was too short on a busy CI runner.
        for _ in 0..<500 where remote.downloads == 0 { try? await Task.sleep(nanoseconds: 10_000_000) }
        #expect(store.loading)
        await store.load() // an ordinary caller is still turned away
        #expect(remote.downloads == 1)
        let second = Task { await store.load(waitForRunning: true) }
        try? await Task.sleep(nanoseconds: 100_000_000)
        open = true
        await first.value; await second.value
        #expect(remote.downloads == 2)
        #expect(store.transactions.map(\.id) == ["n"])
    }
}
