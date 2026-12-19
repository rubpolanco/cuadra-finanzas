import Foundation
import Testing
@testable import Cuadra

@Suite struct CrashSentinelTests {
    private func sentinel() -> CrashSentinel {
        let defaults = UserDefaults(suiteName: "sentinel-\(UUID().uuidString)")!
        return CrashSentinel(defaults: defaults)
    }

    @Test func firstLaunchIsClean() {
        #expect(sentinel().begin() == false)
    }

    @Test func endedRunIsClean() {
        let s = sentinel()
        _ = s.begin()
        s.end()
        #expect(s.begin() == false)
    }

    @Test func runThatNeverEndedIsUnclean() {
        let s = sentinel()
        _ = s.begin()
        #expect(s.begin() == true)
    }

    @Test func returningToForegroundArmsItAgain() {
        let s = sentinel()
        _ = s.begin()
        s.end()
        s.resume()
        #expect(s.begin() == true)
    }
}
