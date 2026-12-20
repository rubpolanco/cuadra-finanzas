import Testing
@testable import Cuadra

@Suite struct PlusAccessTests {
    @Test func theFlagIsOff() {
        #expect(PlusAccess.enabled == false)
    }

    @Test func everyFeatureIsUnlockedWhileTheFlagIsOff() {
        for feature in PlusFeature.allCases {
            #expect(PlusAccess.isUnlocked(feature))
            #expect(PlusAccess.isUnlocked(feature, plusActive: false))
        }
    }

    @Test func onlyAnActivePlusUnlocksWhenTheFlagIsOn() {
        for feature in PlusFeature.allCases {
            #expect(!PlusAccess.isUnlocked(feature, plusActive: false, enabled: true))
            #expect(PlusAccess.isUnlocked(feature, plusActive: true, enabled: true))
        }
    }
}
