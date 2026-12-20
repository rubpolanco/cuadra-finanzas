import Foundation

/// A recorded payment between two members: `from` paid `to`.
struct Settlement: Identifiable, Codable, Hashable {
    var id: String?
    var householdId: String
    var from: String
    var to: String
    var amountCents: Int
    var date: String
    enum CodingKeys: String, CodingKey { case id, householdId = "household_id", from = "from_user", to = "to_user", amountCents = "amount_cents", date = "paid_on" }
}

/// Recording payments between members. Off until the `household_settlements` migration is approved and applied
/// (docs/migrations/2026-12-settle-up-payments.sql). Nothing in the app reads this flag yet, so shipping it changes nothing.
enum SettleUpPayments {
    static let enabled = false

    /// Balances after the recorded payments: the payer's balance goes up by the amount and the receiver's goes down.
    /// People who only appear in a payment count too, so the result still sums to zero.
    static func applying(_ settlements: [Settlement], to balances: [String: Int]) -> [String: Int] {
        var result = balances
        for s in settlements where s.amountCents > 0 && s.from != s.to {
            result[s.from, default: 0] += s.amountCents
            result[s.to, default: 0] -= s.amountCents
        }
        return result
    }

    /// Nil when the payment can be recorded. Mirrors the table checks so bad rows never reach the server.
    enum Problem: Equatable { case notPositive, samePerson, notMember }
    static func problem(from: String, to: String, cents: Int, members: [String]) -> Problem? {
        if cents <= 0 { return .notPositive }
        if from == to { return .samePerson }
        if !members.contains(from) || !members.contains(to) { return .notMember }
        return nil
    }

    /// Open payments after the recorded ones, ready for the existing settle card.
    static func remaining(paid: [(user: String, cents: Int)], settlements: [Settlement], members: [String]) -> [SettleUp.Payment] {
        SettleUp.payments(applying(settlements, to: SettleUp.balances(paid: paid, members: members)))
    }
}
