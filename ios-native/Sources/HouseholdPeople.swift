import Foundation

/// Who an id in a shared space is, from the point of view of the signed-in person.
/// An id that is not a current member (the account was deleted, or the id is unknown) is a former member.
enum HouseholdWho: Equatable { case me, member, former }

enum HouseholdPeople {
    /// An empty member list means the list did not load, so nobody is labelled former from missing data.
    static func who(_ id: String, me: String?, members: [String]) -> HouseholdWho {
        if id == me { return .me }
        if members.isEmpty || members.contains(id) { return .member }
        return .former
    }

    /// Current members plus every payer and everyone named in a recorded payment, so a member who left after paying or being paid still takes their share.
    static func participants(members: [String], settlements: [Settlement], payers: [String] = []) -> [String] {
        Array(Set(members).union(payers).union(settlements.flatMap { [$0.from, $0.to] })).sorted()
    }

    static func caption(_ who: HouseholdWho) -> String {
        switch who {
        case .me: return tr("Pagado por ti")
        case .member: return tr("Otro miembro")
        case .former: return tr("Miembro anterior")
        }
    }

    /// One line per open payment in the settle card.
    static func debtLine(_ p: SettleUp.Payment, me: String?, members: [String], amount: String) -> String {
        let from = who(p.from, me: me, members: members), to = who(p.to, me: me, members: members)
        if from == .me { return trf(to == .former ? "Le debes %@ a un miembro anterior." : "Le debes %@ a otro miembro.", amount) }
        if to == .me { return trf(from == .former ? "Un miembro anterior te debe %@." : "Otro miembro te debe %@.", amount) }
        if from == .former || to == .former { return trf("Un miembro anterior participa en un saldo de %@.", amount) }
        return trf("Un miembro debe %@ a otro.", amount)
    }

    /// Caption of a recorded payment.
    static func settlementLine(_ s: Settlement, me: String?, members: [String]) -> String {
        let from = who(s.from, me: me, members: members), to = who(s.to, me: me, members: members)
        if from == .me { return to == .former ? tr("Pagaste a un miembro anterior") : tr("Pagaste a otro miembro") }
        if to == .me { return from == .former ? tr("Un miembro anterior te pagó") : tr("Otro miembro te pagó") }
        return tr("Pago entre miembros")
    }
}
