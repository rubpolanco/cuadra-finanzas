import Foundation
import Testing
@testable import Cuadra

@Suite(.serialized) @MainActor
struct PaycheckStateTests {
    private func signedIn(_ uid: String) -> Store {
        let store = Store(); store.client.userId = uid; store.client.accessToken = "t"; store.signedIn = true; store.remote = FakeRemote()
        return store
    }
    private func plannedLine(_ id: String, _ kind: PaycheckPlan.Kind, _ target: String, _ cents: Int) -> PaycheckPlan.Line {
        PaycheckPlan.Line(id: id, kind: kind, targetId: target, title: target, needCents: cents, cents: cents, reason: .remainder)
    }
    private var cal: Calendar { .current }
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d))! }

    @Test func oneOffIncomeDoesNotBecomeAnAppPaycheckCandidate() {
        let store = signedIn("unit-test-pay-candidate")
        defer { store.signOutAll() }
        store.transactions = [Tx(id: nil, merchant: "Transferencia", category: "Ingresos", accountName: "Main", amountCents: 100_000, currency: Money.base, occurredOn: "2027-01-15", reviewed: true)]
        #expect(store.paycheckCandidates(now: day(2027, 1, 15), calendar: cal).isEmpty)
    }

    @Test func paycheckCanIdentifyItsRecurringIncomeSourceForEditing() {
        let store = signedIn("unit-test-pay-source")
        defer { store.signOutAll() }
        store.recurringItems = [RecurringItem(id: "salary", name: "Sueldo Acme", amountCents: 100_000, currency: Money.base, category: "Ingresos", accountId: nil, type: "income", frequency: "monthly", nextOn: "2027-01-15", active: true)]
        let check = PaycheckPlan.Paycheck(cents: 100_000, date: day(2027, 1, 15), expected: true, name: "Sueldo Acme")
        #expect(store.paycheckRecurringSource(for: check)?.id == "salary")
    }

    // MARK: State

    @Test func settingsRoundTripAndOldFilesDecode() throws {
        var settings = PaycheckSettings()
        settings.cadence = .semimonthly
        settings.nextPayOverride = "2027-03-15"
        settings.priority = [.goal, .bill, .debt, .envelope]
        settings.excludedGoals = ["g1"]; settings.excludedEnvelopes = ["Salud"]; settings.notify = true
        settings.confirmed["2027-03-01"] = .init(payDate: "2027-03-01", nextPayDate: "2027-03-15", paycheckCents: 100_000, confirmedAt: "2027-03-01T10:00:00Z", month: "2027-03", envelopeCents: ["Salud": 500], goalCents: [:], reservedCents: 900)
        let again = try JSONDecoder().decode(PaycheckSettings.self, from: JSONEncoder().encode(settings))
        #expect(again == settings)
        #expect(try JSONDecoder().decode(PaycheckSettings.self, from: Data("{}".utf8)) == PaycheckSettings())
        // A cadence this version does not know falls back to automatic instead of losing the file.
        let odd = try JSONDecoder().decode(PaycheckSettings.self, from: Data(#"{"cadence":"yearly","notify":true}"#.utf8))
        #expect(odd.cadence == nil && odd.notify)
    }

    @Test func hostileStateIsCutDown() {
        var settings = PaycheckSettings()
        settings.nextPayOverride = "../../x"
        settings.priority = [.unassigned, .unassigned]
        settings.excludedGoals = (0..<1_000).map { "g\($0)" }
        for n in 1...40 { settings.confirmed[String(format: "2027-01-%02d", n % 28 + 1) + (n > 28 ? "x" : "")] = .init(payDate: "", nextPayDate: "bad", paycheckCents: Int.max, confirmedAt: "", month: "", envelopeCents: ["": 5, "ok": -3, "fine": Int.max]) }
        let clean = settings.sanitized()
        #expect(clean.nextPayOverride == nil)
        #expect(clean.priority == PaycheckPlan.defaultPriority)
        #expect(clean.excludedGoals.count == PaycheckSettings.maxExcluded)
        #expect(clean.confirmed.keys.allSatisfy(PaycheckSettings.isDayKey))
        #expect(clean.confirmed.values.allSatisfy { $0.paycheckCents <= PaycheckSettings.maxCents && $0.envelopeCents == ["fine": PaycheckSettings.maxCents] })
    }

    @Test func fileIsWrittenAndWipedOnSignOut() throws {
        let uid = "unit-test-pay-1"
        let store = signedIn(uid)
        store.updatePaycheck { $0.cadence = .weekly; $0.notify = true }
        let url = try #require(Persistence.fileURL("paycheck-\(uid)"))
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(Persistence.loadPaycheck(uid: uid)?.cadence == .weekly)
        store.reloadPaycheck()
        #expect(store.paycheck.notify)
        store.signOutAll()
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(store.paycheck.isDefault)
    }

    @Test func defaultStateKeepsNoFile() throws {
        let uid = "unit-test-pay-2"
        let store = signedIn(uid)
        defer { store.signOutAll() }
        store.updatePaycheck { $0.cadence = .weekly }
        store.updatePaycheck { $0.cadence = nil }
        let url = try #require(Persistence.fileURL("paycheck-\(uid)"))
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func clearAndUnreadableCopiesAreWiped() throws {
        let uid = "unit-test-pay-3"
        #expect(Persistence.savePaycheck({ var s = PaycheckSettings(); s.notify = true; return s }(), uid: uid))
        let url = try #require(Persistence.fileURL("paycheck-\(uid)"))
        try Data("{broken".utf8).write(to: url)
        #expect(Persistence.loadPaycheck(uid: uid) == nil)
        let dir = url.deletingLastPathComponent()
        func asides() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.contains(uid) && $0.contains("unreadable") } }
        #expect(asides().count == 1)
        Persistence.removeUnreadable(uid: uid)
        #expect(asides().isEmpty)
        #expect(Persistence.savePaycheck({ var s = PaycheckSettings(); s.notify = true; return s }(), uid: uid))
        Persistence.clear(uid: uid)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func localModeKeepsAndErasesItsFile() throws {
        defer { Persistence.clear(uid: "local"); UserDefaults.standard.removeObject(forKey: "cuadra.local") }
        let store = Store()
        store.enterLocal()
        store.updatePaycheck { $0.cadence = .biweekly }
        let url = try #require(Persistence.fileURL("paycheck-local"))
        #expect(FileManager.default.fileExists(atPath: url.path))
        store.eraseLocal()
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(store.paycheck.isDefault)
    }

    @Test func backupCarriesTheStateAndOldBackupsHaveNone() throws {
        let uid = "unit-test-pay-4"
        let store = signedIn(uid)
        defer { store.signOutAll() }
        store.updatePaycheck { $0.cadence = .monthly; $0.excludedEnvelopes = ["Salud"] }
        let url = try #require(store.backupFile(to: FileManager.default.temporaryDirectory, name: "paycheck-test.json"))
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try #require(Backup.decode(try Data(contentsOf: url)))
        #expect(decoded.paycheck == store.paycheck)
        let old = #"{"format":"cuadra-backup","version":2,"transactions":[]}"#
        #expect(Backup.decode(Data(old.utf8))?.paycheck == nil)
        // A restore keeps plans already here and adds missing ones; a default state takes the file's.
        var incoming = PaycheckSettings()
        incoming.confirmed["2027-01-01"] = .init(payDate: "2027-01-01", nextPayDate: "2027-01-15", paycheckCents: 5, confirmedAt: "a", month: "2027-01")
        store.mergePaycheck(incoming)
        #expect(store.paycheck.confirmed.keys.contains("2027-01-01") && store.paycheck.cadence == .monthly)
        var changed = incoming
        changed.confirmed["2027-01-01"]?.paycheckCents = 99
        store.mergePaycheck(changed)
        #expect(store.paycheck.confirmed["2027-01-01"]?.paycheckCents == 5)
    }

    // MARK: Apply

    private func planStore(_ uid: String) -> Store {
        let store = signedIn(uid)
        store.budgets = [BudgetRow(category: "Salud", plannedCents: 30_000, rollover: nil), BudgetRow(category: "Hogar", plannedCents: 10_000, rollover: true)]
        store.goals = [Goal(id: "g1", name: "Viaje", targetCents: 500_000, currentCents: 1_000, currency: Money.base, deadline: nil)]
        return store
    }
    private let pay = Calendar.current.date(from: DateComponents(year: 2027, month: 3, day: 1))!
    private let next = Calendar.current.date(from: DateComponents(year: 2027, month: 3, day: 15))!

    @Test func confirmingCallsEachExistingMutatorOnceAndSetsTheRecord() async {
        let store = planStore("unit-test-pay-5")
        defer { store.signOutAll() }
        let before = store.outbox.count
        let lines = [plannedLine("a", .bill, "Renta", 4_000), plannedLine("b", .debt, "Banco", 1_000), plannedLine("c", .envelope, "Salud", 5_000), plannedLine("d", .goal, "g1", 2_000)]
        let result = await store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 20_000, lines: lines)
        #expect(result == .applied)
        #expect(store.budgets.first { $0.category == "Salud" }?.plannedCents == 35_000)
        #expect(store.budgets.first { $0.category == "Hogar" }?.plannedCents == 10_000)
        #expect(store.goals[0].currentCents == 3_000)
        // One budget write per envelope row (saveBudgets, called once) and one goal patch (addToGoal, called once).
        #expect(store.outbox.count - before == store.budgets.count + 1)
        #expect(store.outbox.filter { $0.path.contains("savings_goals") }.count == 1)
        let record = store.paycheck.confirmed[PaycheckSettings.key(pay)]
        #expect(record?.envelopeCents == ["Salud": 5_000] && record?.goalCents == ["g1": 2_000] && record?.reservedCents == 5_000)
        // Bills and debts create no transaction and change no balance.
        #expect(store.transactions.isEmpty)
    }

    @Test func confirmingTheSamePayDateTwiceDoesNothingTheSecondTime() async {
        let store = planStore("unit-test-pay-6")
        defer { store.signOutAll() }
        let lines = [plannedLine("c", .envelope, "Salud", 5_000)]
        #expect(await store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 20_000, lines: lines) == .applied)
        let ops = store.outbox.count
        #expect(await store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 20_000, lines: lines) == .alreadyConfirmed)
        #expect(store.outbox.count == ops)
        #expect(store.budgets.first { $0.category == "Salud" }?.plannedCents == 35_000)
    }

    @Test func aDoubleTapAppliesOnce() async {
        let store = planStore("unit-test-pay-7")
        defer { store.signOutAll() }
        let lines = [plannedLine("c", .envelope, "Salud", 5_000), plannedLine("d", .goal, "g1", 2_000)]
        async let first = store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 20_000, lines: lines)
        async let second = store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 20_000, lines: lines)
        let results = await [first, second]
        #expect(results.filter { $0 == .applied }.count == 1 && results.filter { $0 == .alreadyConfirmed }.count == 1)
        #expect(store.budgets.first { $0.category == "Salud" }?.plannedCents == 35_000)
        #expect(store.goals[0].currentCents == 3_000)
    }

    @Test func overAllocatedOrEmptyPlansChangeNothing() async {
        let store = planStore("unit-test-pay-8")
        defer { store.signOutAll() }
        let ops = store.outbox.count
        #expect(await store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 1_000, lines: [plannedLine("c", .envelope, "Salud", 5_000)]) == .overAllocated)
        #expect(await store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 1_000, lines: [plannedLine("c", .envelope, "Salud", 0)]) == .nothingToApply)
        #expect(store.outbox.count == ops && store.paycheck.confirmed.isEmpty)
        #expect(store.budgets.first { $0.category == "Salud" }?.plannedCents == 30_000)
    }

    @Test func foreignCurrencyGoalsReceiveTheConvertedAmount() async {
        let store = planStore("unit-test-pay-9")
        defer { store.signOutAll() }
        let saved = Store.rates["USD"]
        Store.rates["USD"] = 50
        defer { Store.rates["USD"] = saved }
        store.goals = [Goal(id: "g2", name: "Fondo", targetCents: 500_000, currentCents: 0, currency: "USD", deadline: nil)]
        _ = await store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 20_000, lines: [plannedLine("d", .goal, "g2", 10_000)])
        #expect(store.goals[0].currentCents == 200)
        #expect(store.paycheck.confirmed[PaycheckSettings.key(pay)]?.goalCents == ["g2": 200])
    }

    // MARK: Undo

    @Test func undoTakesTopUpsBackAndFreesTheDate() async {
        let store = planStore("unit-test-pay-10")
        defer { store.signOutAll() }
        let lines = [plannedLine("c", .envelope, "Salud", 5_000), plannedLine("a", .bill, "Renta", 1_000)]
        _ = await store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 20_000, lines: lines)
        // The month of the record is the real current month, so undo is judged against it.
        #expect(store.paycheckUndoState() == .available)
        #expect(await store.undoPaycheckPlan())
        #expect(store.budgets.first { $0.category == "Salud" }?.plannedCents == 30_000)
        #expect(store.paycheck.confirmed.isEmpty)
        #expect(await store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 20_000, lines: lines) == .applied)
    }

    @Test func plansWithGoalContributionsAreNotUndoable() async {
        let store = planStore("unit-test-pay-11")
        defer { store.signOutAll() }
        _ = await store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 20_000, lines: [plannedLine("c", .envelope, "Salud", 5_000), plannedLine("d", .goal, "g1", 2_000)])
        #expect(store.paycheckUndoState() == .hasGoalContributions)
        let ops = store.outbox.count
        #expect(await store.undoPaycheckPlan() == false)
        #expect(store.outbox.count == ops && store.budgets.first { $0.category == "Salud" }?.plannedCents == 35_000)
    }

    @Test func undoIsRefusedWhenTheEnvelopeWasEditedAfterwards() async {
        let store = planStore("unit-test-pay-12")
        defer { store.signOutAll() }
        _ = await store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 20_000, lines: [plannedLine("c", .envelope, "Salud", 5_000)])
        store.budgets[0].plannedCents = 2_000
        #expect(store.paycheckUndoState() == .envelopeChanged)
        #expect(await store.undoPaycheckPlan() == false)
        #expect(Store().paycheckUndoState() == .noPlan)
    }

    // MARK: Forecast note

    @Test func reservedNoteShowsOnlyInsideTheConfirmedPeriod() async {
        let store = planStore("unit-test-pay-13")
        defer { store.signOutAll() }
        _ = await store.confirmPaycheckPlan(payDate: pay, nextPayDate: next, paycheckCents: 20_000, lines: [plannedLine("a", .bill, "Renta", 4_000)])
        #expect(store.paycheckReserved(now: day(2027, 3, 5))?.cents == 4_000)
        #expect(store.paycheckReserved(now: day(2027, 3, 14))?.cents == 4_000)
        #expect(store.paycheckReserved(now: day(2027, 3, 15)) == nil)
        #expect(store.paycheckReserved(now: day(2027, 2, 28)) == nil)
    }

    // MARK: Card

    @Test func cardShowsOnlyWhileNoPlanIsConfirmedForThatPaycheck() async {
        let store = planStore("unit-test-pay-14")
        defer { store.signOutAll() }
        store.recurringItems = [RecurringItem(id: "r1", name: "Sueldo", amountCents: 100_000, currency: Money.base, category: "x", accountId: nil, type: "income", frequency: "monthly", nextOn: "2027-03-15", active: true)]
        #expect(store.paycheckForCard(now: day(2027, 3, 10)) == nil)
        #expect(store.paycheckForCard(now: day(2027, 3, 12))?.expected == true)
        _ = await store.confirmPaycheckPlan(payDate: day(2027, 3, 15), nextPayDate: day(2027, 4, 15), paycheckCents: 100_000, lines: [plannedLine("c", .envelope, "Salud", 5_000)])
        #expect(store.paycheckForCard(now: day(2027, 3, 12)) == nil)
        // A paycheck just added shows for 3 days.
        store.recurringItems = []
        store.transactions = [Tx(id: "t", merchant: "Pago", category: "Ingresos", accountName: "x", amountCents: 80_000, currency: Money.base, occurredOn: "2027-06-01", reviewed: true)]
        #expect(store.paycheckForCard(now: day(2027, 6, 3))?.expected == false)
        #expect(store.paycheckForCard(now: day(2027, 6, 5)) == nil)
    }
}
