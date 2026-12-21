import Foundation
import Testing
@testable import Cuadra

@MainActor @Suite struct UnusualNoticeTests {
    private func finding(_ id: String, date: String = "2027-03-15", cents: Int = 123_456, kind: UnusualSpending.Kind = .merchantSpike) -> UnusualSpending.Finding {
        UnusualSpending.Finding(id: id, kind: kind, txIds: [id], severity: .high, date: date, merchant: "Ferretería Sol", category: "Compras", reason: .init(amountCents: cents, typicalCents: 10_000, priorCount: 5))
    }
    private func on() -> UnusualState { var s = UnusualState(); s.notify = true; return s }
    private func plan(_ list: [UnusualSpending.Finding], _ state: UnusualState, hidden: Bool = false) -> (plan: UnusualNotice.Plan?, seen: [String]) {
        UnusualNotice.plan(findings: list, state: state, today: "2027-03-15", since: "2027-03-13", hidden: hidden)
    }

    @Test func offMeansNothingAndNothingIsMarkedSeen() {
        let r = plan([finding("a")], UnusualState())
        #expect(r.plan == nil && r.seen.isEmpty)
    }

    @Test func aNewFindingGetsOneNoteWithThePrefix() throws {
        let r = plan([finding("a"), finding("b")], on())
        let p = try #require(r.plan)
        #expect(p.id == "cuadra-unusual.a" && p.id.hasPrefix(UnusualNotice.prefix))
        #expect(p.body.contains("Ferretería Sol") && p.body.contains(UnusualCopy.money(123_456)))
        #expect(r.seen == ["a", "b"])
    }

    @Test func anAnnouncedFindingIsNotAnnouncedAgain() {
        var s = on(); s.markNotified(["a"])
        #expect(plan([finding("a")], s).plan == nil)
        #expect(plan([finding("a"), finding("b")], s).plan?.id == "cuadra-unusual.b")
    }

    @Test func onlyOneNoteADay() {
        var s = on(); s.lastNotifiedOn = "2027-03-15"
        let r = plan([finding("a")], s)
        #expect(r.plan == nil && r.seen == ["a"])
        s.lastNotifiedOn = "2027-03-14"
        #expect(plan([finding("a")], s).plan != nil)
    }

    @Test func oldFindingsAreNotAnnounced() {
        #expect(plan([finding("a", date: "2027-03-01")], on()).seen.isEmpty)
    }

    @Test func privateModeBodyHasNoAmountsOrNames() throws {
        let p = try #require(plan([finding("a")], on(), hidden: true).plan)
        #expect(!p.body.contains("123") && !p.body.contains("Ferretería") && !p.body.contains(UnusualCopy.money(123_456)))
        #expect(p.title == UnusualCopy.kindTitle(.merchantSpike))
    }

    @Test func tappingTheNoteOpensTheScreen() {
        #expect(NotificationRoute.sheet(forIdentifier: "cuadra-unusual.u1") == .unusual)
        #expect(NotificationRoute.sheet(forIdentifier: "cuadra-cash.2027-01-20") == .cashFlow)
    }

    @Test func askUnderstandsBothLanguages() {
        for q in ["¿Hay cargos inusuales?", "cargos inusuales", "Any unusual charges?", "gastos inusuales este mes", "unusual spending"] { #expect(AskParser.parse(q) == .unusual) }
        #expect(AskParser.parse("¿Cuánto gasté este mes?") != .unusual)
    }

    @Test func askAnswersFromTheEngineFindings() {
        var data = AskData()
        #expect(AskEngine.answer(.unusual, data).text == tr("No hay cargos inusuales en los últimos 14 días.") && AskEngine.answer(.unusual, data).figures.isEmpty)
        data.unusual = [finding("a"), finding("b", cents: 5_000, kind: .duplicate)]
        let answer = AskEngine.answer(.unusual, data)
        #expect(answer.figures == [123_456, 5_000] && answer.destination == .unusual)
        #expect(answer.text.contains(UnusualCopy.money(123_456)) && answer.text.contains(UnusualCopy.money(5_000)) && answer.text.contains("2"))
        #expect(AskDestination.unusual.target == .sheet(.unusual))
    }

    @Test func coachHasAtMostOneUnusualLineAndOnlyForTheOnesBeyondTheCard() {
        func tips(_ more: Int) -> [Coach.Tip] { Coach.tips(transactions: [], budgets: [], recurring: [], debts: [], unusualMore: more, convert: { a, _ in a }) }
        #expect(tips(0).filter { $0.kind == .unusual }.isEmpty)
        let two = tips(2).filter { $0.kind == .unusual }
        #expect(two.count == 1 && two[0].title == trf("%lld cargos inusuales más por revisar", 2))
    }
}
