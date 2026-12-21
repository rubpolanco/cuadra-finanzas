import Foundation
import Testing
@testable import Cuadra

@Suite(.serialized) @MainActor
struct PaycheckAskTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day))! }

    @Test(arguments: [
        "¿Cómo reparto mi pago?", "cómo reparto mi pago", "como reparto mi sueldo", "how should I split my paycheck", "How do I split my paycheck?",
        "¿Cómo distribuyo mi quincena?", "what should I do with my paycheck",
    ])
    func splitQuestionsParseToThePaycheckIntent(_ question: String) {
        #expect(AskParser.parse(question) == .paycheck)
    }

    @Test(arguments: ["¿Qué pagos vienen pronto?", "¿Cuánto pago en suscripciones?", "¿Cuánto gasté este mes?", "¿Cómo va mi presupuesto?", "¿Cuánto puedo gastar hoy?"])
    func otherQuestionsKeepTheirIntent(_ question: String) {
        #expect(AskParser.parse(question) != .paycheck)
    }

    private func data() -> AskData {
        var data = AskData()
        let check = PaycheckPlan.Paycheck(cents: 300_000, date: d(2027, 1, 1), expected: false, name: "Sueldo")
        let rec = RecurringItem(id: "r", name: "Renta", amountCents: 100_000, currency: "USD", category: "x", accountId: nil, type: "expense", frequency: "monthly", nextOn: "2027-01-05", active: true)
        let input = PaycheckPlan.Input(paycheckCents: 300_000, payDate: d(2027, 1, 1), nextPayDate: d(2027, 2, 1), today: d(2027, 1, 1), recurring: [rec],
                                       budgets: [BudgetRow(category: "Salud", plannedCents: 30_000, rollover: nil)], envelopeRemainingCents: ["Salud": 0],
                                       convert: { cents, cur in cur == "USD" ? cents : nil }, calendar: cal)
        data.paycheck = (check: check, output: PaycheckPlan.propose(input))
        return data
    }

    @Test func theAnswerQuotesTheEngineNumbersOnly() throws {
        let data = data()
        let out = try #require(data.paycheck?.output)
        let answer = AskEngine.answer(.paycheck, data)
        #expect(answer.figures == [300_000, 100_000, 30_000, 0, 170_000])
        #expect(out.reservedCents == 100_000 && out.unassignedCents == 170_000)
        for cents in answer.figures { #expect(answer.text.contains(AskEngine.money(cents))) }
        #expect(answer.destination == .paycheck && answer.understood)
    }

    @Test func aShortPaycheckSaysWhatIsMissing() throws {
        var data = data()
        var input = PaycheckPlan.Input(paycheckCents: 50_000, payDate: d(2027, 1, 1), nextPayDate: d(2027, 2, 1), today: d(2027, 1, 1), recurring: [], convert: { c, _ in c }, calendar: cal)
        input.recurring = [RecurringItem(id: "r", name: "Renta", amountCents: 100_000, currency: "USD", category: "x", accountId: nil, type: "expense", frequency: "monthly", nextOn: "2027-01-05", active: true)]
        let out = PaycheckPlan.propose(input)
        data.paycheck = (check: PaycheckPlan.Paycheck(cents: 50_000, date: d(2027, 1, 1), expected: false, name: "Sueldo"), output: out)
        let answer = AskEngine.answer(.paycheck, data)
        #expect(out.shortfallCents == 50_000)
        #expect(answer.figures.last == 50_000 && answer.text.contains(AskEngine.money(50_000)))
    }

    @Test func withoutKnownIncomeItPointsToRecurring() {
        let answer = AskEngine.answer(.paycheck, AskData())
        #expect(answer.figures.isEmpty && answer.understood && answer.destination == .paycheck)
    }

    @Test func destinationOpensThePlanSheet() {
        #expect(AskDestination.paycheck.target == .sheet(.paycheck))
        #expect(!AskDestination.paycheck.title.isEmpty)
    }

    @Test func storeSnapshotCarriesTheProposal() {
        let store = Store(); store.isDemo = true
        store.recurringItems = [RecurringItem(id: "r1", name: "Sueldo", amountCents: 100_000, currency: Money.base, category: "x", accountId: nil, type: "income", frequency: "monthly", nextOn: Fmt.day.string(from: Date()), active: true)]
        let data = store.askData()
        #expect(data.paycheck?.output.paycheckCents == 100_000)
        #expect(AskEngine.answer(.paycheck, data).figures.first == 100_000)
        #expect(Store().askData().paycheck == nil)
    }

    // MARK: Notification

    @Test func noticeFiresAtNineOnPaydayAndOnlyOncePerDate() {
        let pay = d(2027, 5, 14)
        let early = PaycheckNotice.plan(payDate: pay, confirmed: [], now: d(2027, 5, 10), notified: nil, calendar: cal)
        #expect(early?.id == "cuadra-pay.2027-05-14")
        #expect(early.map { cal.component(.hour, from: $0.fire) } == 9 && early.map { cal.component(.day, from: $0.fire) } == 14)
        // Today, already past 9: a minute from now.
        let late = d(2027, 5, 14).addingTimeInterval(15 * 3_600)
        #expect(PaycheckNotice.plan(payDate: pay, confirmed: [], now: late, notified: nil, calendar: cal)?.fire == late.addingTimeInterval(60))
        #expect(PaycheckNotice.plan(payDate: pay, confirmed: [], now: d(2027, 5, 10), notified: "2027-05-14", calendar: cal) == nil)
        #expect(PaycheckNotice.plan(payDate: pay, confirmed: ["2027-05-14"], now: d(2027, 5, 10), notified: nil, calendar: cal) == nil)
        #expect(PaycheckNotice.plan(payDate: pay, confirmed: [], now: d(2027, 5, 15), notified: nil, calendar: cal) == nil)
        #expect(PaycheckNotice.plan(payDate: nil, confirmed: [], now: d(2027, 5, 10), notified: nil, calendar: cal) == nil)
    }

    @Test func tappingThePayNoteOpensThePlan() {
        #expect(NotificationRoute.sheet(forIdentifier: "cuadra-pay.2027-05-14") == .paycheck)
        #expect(NotificationRoute.sheet(forIdentifier: "cuadra-cash.2027-05-14") == .cashFlow)
        #expect(PaycheckNotice.prefix == "cuadra-pay.")
    }
}
