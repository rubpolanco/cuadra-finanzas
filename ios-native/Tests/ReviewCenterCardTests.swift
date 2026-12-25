import Foundation
import Testing
@testable import Cuadra

@Suite(.serialized) @MainActor
struct ReviewCenterCardTests {
    @Test func emptyReviewSnapshotHasNoPendingItems() {
        let store = Store()
        store.transactions = []
        store.recurringItems = []
        store.unusualOpen = []
        #expect(ReviewCenterSnapshot.make(store: store).total == 0)
    }
}
