import Foundation

/// Features proposed for a paid tier (see docs/PLUS_PROPOSAL.md). Listing a feature here does not gate it.
enum PlusFeature: String, CaseIterable {
    case aiAssistant, receiptScan, sharedGroups, advancedReports, extraRules, subscriptionTools
}

/// The one place a future paid tier would be checked. While `enabled` is false nothing is gated and nothing can be bought:
/// there is no product, purchase or paywall code in the app.
enum PlusAccess {
    static let enabled = false

    /// True when the feature may be used. Always true while Plus is off; `plusActive` is only read once Plus exists.
    static func isUnlocked(_ feature: PlusFeature, plusActive: Bool = false, enabled: Bool = PlusAccess.enabled) -> Bool {
        !enabled || plusActive
    }
}
