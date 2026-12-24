import Foundation
import Testing
@testable import Cuadra

@Suite struct HomeCardPreferencesTests {
    @Test func placementIsScopedAndDefaultsToTop() {
        let defaults = UserDefaults(suiteName: "HomeCardPreferencesTests-\(UUID().uuidString)")!
        #expect(HomeCardPreferences.placement(uid: "user-a", defaults: defaults) == .top)
        HomeCardPreferences.save(.bottom, uid: "user-a", defaults: defaults)
        #expect(HomeCardPreferences.placement(uid: "user-a", defaults: defaults) == .bottom)
        #expect(HomeCardPreferences.placement(uid: "user-b", defaults: defaults) == .top)
    }

    @Test func clearRestoresDefault() {
        let defaults = UserDefaults(suiteName: "HomeCardPreferencesTests-\(UUID().uuidString)")!
        HomeCardPreferences.save(.hidden, uid: "user-a", defaults: defaults)
        HomeCardPreferences.clear(uid: "user-a", defaults: defaults)
        #expect(HomeCardPreferences.placement(uid: "user-a", defaults: defaults) == .top)
    }
}
