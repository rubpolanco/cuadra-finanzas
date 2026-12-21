import Testing
@testable import Cuadra

/// Characterization first: these pin SettleUp outputs as they were before former members were labelled.
@Suite struct SettleUpCharacterizationTests {
    @Test func pinnedExactBalances() {
        // total 12_502 / 3 people = 4_167 rem 1: lowest id "a" takes the extra cent.
        let b = SettleUp.balances(paid: [(user: "a", cents: 10_001), (user: "b", cents: 2_501)], members: ["a", "b", "c"])
        #expect(b == ["a": 5_833, "b": -1_666, "c": -4_167])
        #expect(b.values.reduce(0, +) == 0)
        #expect(SettleUp.payments(b) == [.init(from: "c", to: "a", cents: 4_167), .init(from: "b", to: "a", cents: 1_666)])
    }
    @Test func pinnedPaymentsWithSettlement() {
        let s = Settlement(id: nil, householdId: "h", from: "b", to: "a", amountCents: 1_000, date: "2027-01-01")
        let rest = SettleUpPayments.remaining(paid: [(user: "a", cents: 10_000)], settlements: [s], members: ["a", "b"])
        #expect(rest == [.init(from: "b", to: "a", cents: 4_000)])
    }
}

@Suite struct FormerMemberTests {
    @Test func whoResolvesMeMemberAndFormer() {
        #expect(HouseholdPeople.who("me", me: "me", members: ["me", "b"]) == .me)
        #expect(HouseholdPeople.who("b", me: "me", members: ["me", "b"]) == .member)
        #expect(HouseholdPeople.who("gone", me: "me", members: ["me", "b"]) == .former)
    }
    @Test func unknownMemberListNeverLabelsAnyoneFormer() {
        #expect(HouseholdPeople.who("x", me: "me", members: []) == .member)
        #expect(HouseholdPeople.who("x", me: nil, members: ["a"]) == .former)
    }
    @Test func formerPayerStillCountsInBalances() {
        // "gone" paid 90 and left; a and b stay. Everyone owes 30, so gone is owed 60.
        let paid: [(user: String, cents: Int)] = [(user: "gone", cents: 9_000)]
        let b = SettleUp.balances(paid: paid, members: ["a", "b"])
        #expect(b == ["gone": 6_000, "a": -3_000, "b": -3_000])
        #expect(HouseholdPeople.who("gone", me: "a", members: ["a", "b"]) == .former)
    }
    @Test func formerPersonInOnlyASettlementKeepsTheirShare() {
        let s = Settlement(id: nil, householdId: "h", from: "gone", to: "a", amountCents: 1_000, date: "2027-01-01")
        let members = HouseholdPeople.participants(members: ["a", "b"], settlements: [s])
        #expect(Set(members) == ["a", "b", "gone"])
        let paid: [(user: String, cents: Int)] = [(user: "a", cents: 9_000)]
        let rest = SettleUpPayments.remaining(paid: paid, settlements: [s], members: members)
        #expect(rest.reduce(0) { $0 + $1.cents } == 5_000)
        #expect(SettleUp.balances(paid: paid, members: members).values.reduce(0, +) == 0)
    }
    @Test func unknownIdNeverCrashes() {
        #expect(SettleUp.balances(paid: [(user: "", cents: 100)], members: []) == ["": 0])
        #expect(SettleUp.payments(["": 0]).isEmpty)
        #expect(HouseholdPeople.who("", me: "", members: ["a"]) == .me)
    }
    @Test func captionsUseTheLocalizedFormerWording() {
        #expect(HouseholdPeople.caption(.former) == tr("Miembro anterior"))
        #expect(HouseholdPeople.caption(.me) == tr("Pagado por ti"))
        #expect(HouseholdPeople.caption(.member) == tr("Otro miembro"))
        #expect(Set([HouseholdWho.me, .member, .former].map(HouseholdPeople.caption)).count == 3)
    }
}
