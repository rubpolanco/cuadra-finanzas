import Foundation
import Testing
@testable import Cuadra

@Suite struct LockGraceTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func noGraceAlwaysLocks() {
        #expect(LockGrace.shouldLock(leftAt: now.addingTimeInterval(-1), now: now, grace: 0))
    }

    @Test func backWithinTheGraceStaysUnlocked() {
        #expect(!LockGrace.shouldLock(leftAt: now.addingTimeInterval(-59), now: now, grace: 60))
    }

    @Test func backAtOrAfterTheGraceLocks() {
        #expect(LockGrace.shouldLock(leftAt: now.addingTimeInterval(-60), now: now, grace: 60))
        #expect(LockGrace.shouldLock(leftAt: now.addingTimeInterval(-3_600), now: now, grace: 300))
    }

    @Test func anUnknownDepartureLocks() {
        #expect(LockGrace.shouldLock(leftAt: nil, now: now, grace: 300))
    }

    @Test func aClockSetBackLocks() {
        #expect(LockGrace.shouldLock(leftAt: now.addingTimeInterval(120), now: now, grace: 300))
    }
}
