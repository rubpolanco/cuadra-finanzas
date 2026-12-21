import Testing
import Foundation
import SwiftUI
import UIKit
@testable import Cuadra

/// Characterization tests: they pin what the app does today, with synthetic data only.
/// A test marked KNOWN DEFECT documents behavior that looks wrong; changing it needs an explicit decision.

@Suite(.serialized) @MainActor
struct MoneyCharacterizationTests {
    private func tx(_ cents: Int, currency: String = "DOP", on day: String = "2026-01-05") -> Tx {
        Tx(id: "t", merchant: "Synthetic", category: "Hogar", accountName: "Test", amountCents: cents, currency: currency, occurredOn: day, reviewed: true, tags: nil)
    }

    @Test func amountIsCentsDividedByOneHundred() {
        #expect(tx(-284000).amount == -2840.0)
        #expect(tx(1).amount == 0.01)
    }

    @Test func decodesServerJSONWithSnakeCaseKeys() throws {
        let json = #"{"id":"x","merchant":"M","category":"C","account_name":"A","amount_cents":12345,"currency":"USD","occurred_on":"2026-02-03","reviewed":false}"#
        let decoded = try JSONDecoder().decode(Tx.self, from: Data(json.utf8))
        #expect(decoded.amountCents == 12345)
        #expect(decoded.accountName == "A")
        #expect(decoded.tags == nil)
    }

    @Test func integerCentsSumIsExactButDoubleSumIsOnlyClose() {
        let items = Array(repeating: tx(10), count: 10)
        #expect(items.reduce(0) { $0 + $1.amountCents } == 100)
        let doubleSum = items.reduce(0.0) { $0 + $1.amount }
        #expect(abs(doubleSum - 1.0) < 1e-9)
    }

    @Test func moneyTextShowsTheCurrencysOwnDecimals() {
        #expect(moneyText(1234.56, currency: "DOP").filter(\.isNumber) == "123456")
        #expect(moneyText(0, currency: "DOP").filter(\.isNumber) == "000")
        #expect(moneyText(0.05, currency: "USD").filter(\.isNumber) == "005")
        // Currencies without minor units stay whole.
        #expect(moneyText(1234.56, currency: "JPY").filter(\.isNumber) == "1235")
    }

    @Test func moneyTextKeepsTheSignOfNegativeAmounts() {
        let text = moneyText(-42.5, currency: "DOP")
        #expect(text.filter(\.isNumber) == "4250")
        #expect(text.contains("-") || text.contains("\u{2212}") || text.contains("("))
    }

    @Test func convertedUsesRateTableAndFallsBackToOne() {
        let saved = Store.rates
        defer { Store.rates = saved }
        Store.rates = ["DOP": 1, "USD": 60.5]
        let store = Store()
        #expect(store.converted(100, from: "USD") == 6050)
        #expect(store.converted(100, from: "DOP") == 100)
        // An unknown currency is still counted 1 to 1, but it is now reported.
        #expect(store.converted(100, from: "XXX") == 100)
    }

    @Test func transferMovesBalancesWithoutTouchingSpendingOrNetWorth() async {
        let saved = Store.rates
        defer { Store.rates = saved }
        Store.rates = ["DOP": 1]
        let store = Store()
        store.isDemo = true
        let a = Account(id: "a", name: "A", institution: "I", accountType: "checking", currency: "DOP", balanceCents: 10_000, lastFour: nil, origin: "manual")
        let b = Account(id: "b", name: "B", institution: "I", accountType: "checking", currency: "DOP", balanceCents: 5_000, lastFour: nil, origin: "manual")
        store.accounts = [a, b]
        store.transactions = [tx(-2_500)]
        let before = store.accountsTotalBase
        let spentBefore = Aggregates.totals(store.transactions) { store.converted($0, from: $1) }

        let ok = await store.recordTransfer(from: a, to: b, amount: 40, received: 40, note: nil)

        #expect(ok)
        #expect(store.accounts.map(\.balanceCents) == [6_000, 9_000])
        #expect(store.transfers.count == 1)
        #expect(store.accountsTotalBase == before)
        #expect(Aggregates.totals(store.transactions) { store.converted($0, from: $1) } == spentBefore)
    }

    @Test func netWorthConvertsEachAccountAtItsRate() {
        let saved = Store.rates
        defer { Store.rates = saved }
        Store.rates = ["DOP": 1, "USD": 60.5]
        let store = Store()
        store.accounts = [
            Account(id: "a", name: "A", institution: "I", accountType: "checking", currency: "DOP", balanceCents: 10_000, lastFour: nil, origin: "manual"),
            Account(id: "b", name: "B", institution: "I", accountType: "checking", currency: "USD", balanceCents: 5_000, lastFour: nil, origin: "manual"),
        ]
        #expect(store.accountsTotalBase == 100 + 50 * 60.5)
        #expect(store.netWorthBase == store.accountsTotalBase)
    }

    @Test func signOutDropsPendingWritesAndPerAccountState() async {
        let uid = "unit-test-signout"
        let store = Store()
        store.client.userId = uid
        store.client.accessToken = "unit-test-token"
        store.signedIn = true
        await store.addGoal(name: "G", target: 10, current: 0)
        store.debtPayments = [DebtPayment(id: "p", debtId: "d", amountCents: 100, paidOn: "2026-01-01")]
        #expect(store.pendingCount == 1)
        #expect(!Persistence.loadOutbox(uid: uid).isEmpty)

        store.signOutAll()

        #expect(store.pendingCount == 0)
        #expect(store.debtPayments.isEmpty)
        #expect(store.transactions.isEmpty)
        #expect(Persistence.loadOutbox(uid: uid).isEmpty)
        #expect(!store.client.isSignedIn)
    }

    @Test func currencyWithoutRateIsReported() {
        let saved = Store.rates
        defer { Store.rates = saved }
        Store.rates = ["DOP": 1]
        let store = Store()
        store.accounts = [Account(id: "a", name: "N", institution: "I", accountType: "checking", currency: "XXX", balanceCents: 100, lastFour: nil, origin: "manual")]
        #expect(store.currenciesMissingRate == ["XXX"])
        Store.rates["XXX"] = 2
        #expect(store.currenciesMissingRate.isEmpty)
    }
}

struct DateRuleCharacterizationTests {
    @Test func monthlyAdvanceClampsToMonthEnd() {
        #expect(advanceDateString("2026-01-31", frequency: "monthly") == "2026-02-28")
    }

    @Test func recurrenceKeepsTheOriginalDayAfterShortMonths() {
        #expect(recurrenceDate(from: "2026-01-31", frequency: "monthly", step: 0) == "2026-01-31")
        #expect(recurrenceDate(from: "2026-01-31", frequency: "monthly", step: 1) == "2026-02-28")
        #expect(recurrenceDate(from: "2026-01-31", frequency: "monthly", step: 2) == "2026-03-31")
        #expect(recurrenceDate(from: "2026-12-28", frequency: "weekly", step: 2) == "2027-01-11")
        #expect(recurrenceDate(from: "2024-02-29", frequency: "yearly", step: 4) == "2028-02-29")
    }

    @Test func weeklyAndYearlyAdvance() {
        #expect(advanceDateString("2026-12-28", frequency: "weekly") == "2027-01-04")
        #expect(advanceDateString("2024-02-29", frequency: "yearly") == "2025-02-28")
    }

    @Test func invalidDateIsReturnedUnchanged() {
        #expect(advanceDateString("not-a-date", frequency: "monthly") == "not-a-date")
    }

    @Test func dueDayIsCappedAtTwentyEight() {
        let date = nextDueDate(dueDay: 31)
        #expect(date.map { Calendar.current.component(.day, from: $0) } == 28)
        #expect(nextDueDate(dueDay: nil) == nil)
    }

    @Test func reportPeriodCutoffs() {
        #expect(ReportPeriod.all.cutoff == "0000-00-00")
        #expect(ReportPeriod.month.cutoff.hasSuffix("-01"))
        #expect(ReportPeriod.year.cutoff.hasSuffix("-01-01"))
        #expect(ReportPeriod.quarter.cutoff < ReportPeriod.month.cutoff)
    }
}

struct ImportCharacterizationTests {
    @Test func csvHandlesQuotedCommasAndEscapedQuotes() {
        let rows = parseCsvText("a,b\n1,\"x,y\"\n2,\"say \"\"hi\"\"\"")
        #expect(rows == [["a", "b"], ["1", "x,y"], ["2", "say \"hi\""]])
    }

    @Test func amountParsing() {
        #expect(parseImportAmount("RD$1,234.50") == 1234.5)
        #expect(parseImportAmount("(500.00)") == -500)
        #expect(parseImportAmount("12") == 12)
        #expect(parseImportAmount("-1,200.50") == -1200.5)
    }

    @Test func thousandsAndDecimalSeparatorsAreToldApart() {
        #expect(parseImportAmount("1,234") == 1234)
        #expect(parseImportAmount("12,345,678") == 12345678)
        #expect(parseImportAmount("1.234,56") == 1234.56)
        #expect(parseImportAmount("1.234.567,89") == 1234567.89)
        #expect(parseImportAmount("12,50") == 12.5)
        #expect(parseImportAmount("0,500") == 0.5)
        #expect(parseImportAmount("1.234.567") == 1234567)
    }

    @Test func dateParsing() {
        #expect(parseImportDate("2026-03-04T10:00:00") == "2026-03-04")
        #expect(parseImportDate("25/12/2026") == "2026-12-25")
        #expect(parseImportDate("garbage") == "")
    }

    @Test func slashDatesAreDayFirstUnlessImpossible() {
        #expect(parseImportDate("05/12/2026") == "2026-12-05")
        #expect(parseImportDate("12/25/2026") == "2026-12-25")
        #expect(parseImportDate("07/03/26") == "2026-03-07")
        #expect(parseImportDate("13/13/2026") == "")
    }

    @Test func normalizesBankCsv() {
        let rows = parseCsvText("Fecha,Descripción,Monto\n2026-01-05,Super,\"-1,200.50\"")
        let imported = normalizeImportedCsv(rows)
        #expect(imported.count == 1)
        #expect(imported[0].merchant == "Super")
        #expect(imported[0].amount == -1200.5)
        #expect(imported[0].category == "Sin categoría")
        #expect(imported[0].date == "2026-01-05")
    }

    @Test func skipsZeroAndEmptyRows() {
        let rows = parseCsvText("date,description,amount\n2026-01-05,,10\n2026-01-06,Zero,0")
        #expect(normalizeImportedCsv(rows).isEmpty)
    }
}

@Suite(.serialized)
struct PersistenceTests {
    private func removeLeftovers(_ uid: String) {
        Persistence.clear(uid: uid)
        guard let dir = Persistence.fileURL("x")?.deletingLastPathComponent(),
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names where name.contains(uid) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(name)) }
    }
    private func sample(_ cents: Int = -999) -> Snapshot {
        let item = Tx(id: "a", merchant: "M", category: "C", accountName: "A", amountCents: cents, currency: "DOP", occurredOn: "2026-01-01", reviewed: false, tags: ["x"])
        return Snapshot(transactions: [item], accounts: [], debts: [], goals: [], budgets: [], transfers: [], recurring: [], rules: [], payments: nil)
    }

    @Test func snapshotWithoutVersionOrPaymentsStillDecodes() throws {
        let legacy = #"{"transactions":[],"accounts":[],"debts":[],"goals":[],"budgets":[],"transfers":[],"recurring":[],"rules":[]}"#
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(legacy.utf8))
        #expect(snapshot.payments == nil)
        #expect(snapshot.version == nil)
    }

    @Test func savedSnapshotIsStampedAndKeepsAmounts() throws {
        let uid = "unit-test-snapshot"
        defer { removeLeftovers(uid) }
        try Persistence.saveNow(sample(), uid: uid)
        let loaded = try #require(Persistence.load(uid: uid))
        #expect(loaded.version == Persistence.snapshotVersion)
        #expect(loaded.transactions == sample().transactions)
    }

    @Test func unreadableSnapshotIsMovedAsideNotOverwritten() throws {
        let uid = "unit-test-corrupt"
        defer { removeLeftovers(uid) }
        let url = try #require(Persistence.fileURL("snapshot-\(uid)"))
        try Data("{not json".utf8).write(to: url)
        #expect(Persistence.load(uid: uid) == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let dir = url.deletingLastPathComponent()
        let kept = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains(uid) && $0.contains("unreadable") }
        #expect(kept.count == 1)
        let preserved = try Data(contentsOf: dir.appendingPathComponent(kept[0]))
        #expect(String(decoding: preserved, as: UTF8.self) == "{not json")
    }

    @Test func olderSnapshotNeverOverwritesNewer() throws {
        let uid = "unit-test-order"
        defer { removeLeftovers(uid) }
        #expect(try Persistence.write(sample(-111), uid: uid, sequence: 2))
        #expect(try Persistence.write(sample(-222), uid: uid, sequence: 1) == false)
        let loaded = try #require(Persistence.load(uid: uid))
        #expect(loaded.transactions.first?.amountCents == -111)
    }

    @Test func rejectedWritesSurviveRestartAndClear() {
        let uid = "unit-test-rejected"
        defer { removeLeftovers(uid) }
        let item = RejectedOp(op: PendingOp(id: "9", method: "POST", path: "/rest/v1/transactions", body: Data([7]), upsert: true), reason: "400: x")
        #expect(Persistence.saveRejected([item], uid: uid))
        #expect(Persistence.loadRejected(uid: uid).first?.reason == "400: x")
        Persistence.clear(uid: uid)
        #expect(Persistence.loadRejected(uid: uid).isEmpty)
    }

    @Test func outboxSurvivesWriteAndReload() {
        let uid = "unit-test-outbox"
        defer { removeLeftovers(uid) }
        let op = PendingOp(id: "1", method: "POST", path: "/rest/v1/x", body: Data([1, 2, 3]), upsert: true)
        #expect(Persistence.saveOutbox([op], uid: uid))
        let loaded = Persistence.loadOutbox(uid: uid)
        #expect(loaded.count == 1)
        #expect(loaded.first?.body == Data([1, 2, 3]))
        #expect(Persistence.saveOutbox([], uid: uid))
        #expect(Persistence.loadOutbox(uid: uid).isEmpty)
    }

    @Test func unreadableOutboxIsPreserved() throws {
        let uid = "unit-test-outbox-corrupt"
        defer { removeLeftovers(uid) }
        let url = try #require(Persistence.fileURL("outbox-\(uid)"))
        try Data("garbage".utf8).write(to: url)
        #expect(Persistence.loadOutbox(uid: uid).isEmpty)
        let dir = url.deletingLastPathComponent()
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.contains(uid) && $0.contains("unreadable") })
    }
}

struct ContrastTests {
    private func luminance(_ color: Color) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        func linear(_ c: CGFloat) -> Double { let v = Double(c); return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
    private func ratio(_ a: Color, _ b: Color) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test func textColorsMeetAA_OnPageAndCardBackgrounds() {
        let themes: [(String, CuadraTheme)] = [
            ("light", .resolve(.light, system: .light)),
            ("dark", .resolve(.dark, system: .dark)),
            ("amoled", .resolve(.amoled, system: .dark)),
        ]
        for (name, theme) in themes {
            for (bgName, background) in [("paper", theme.paper), ("surface", theme.surface)] {
                for (textName, text) in [("ink", theme.ink), ("muted", theme.muted), ("incomeText", theme.incomeText), ("dangerText", theme.dangerText), ("warnText", theme.warnText)] {
                    let value = ratio(text, background)
                    #expect(value >= 4.5, "\(name) \(textName) on \(bgName) is \(value)")
                }
            }
        }
    }
}

struct AggregateTests {
    private func tx(_ cents: Int, _ currency: String = "DOP", category: String = "Alimentación", merchant: String = "Super", on day: String = "2026-03-05") -> Tx {
        Tx(id: nil, merchant: merchant, category: category, accountName: "Test", amountCents: cents, currency: currency, occurredOn: day, reviewed: true, tags: nil)
    }

    @Test func allowanceSpreadsWhatIsLeftOverRemainingDaysIncludingToday() throws {
        let mid = try #require(Aggregates.allowance(planned: 3000, spent: 1200, today: 16, daysInMonth: 30))
        #expect(mid.remaining == 1800)
        #expect(mid.daysLeft == 15)
        #expect(mid.perDay == 120)
        #expect(!mid.isOver)
        let lastDay = try #require(Aggregates.allowance(planned: 500, spent: 100, today: 30, daysInMonth: 30))
        #expect(lastDay.daysLeft == 1 && lastDay.perDay == 400)
        let over = try #require(Aggregates.allowance(planned: 1000, spent: 1300, today: 10, daysInMonth: 30))
        #expect(over.isOver && over.remaining == -300 && over.perDay == 0)
        #expect(Aggregates.allowance(planned: 0, spent: 50, today: 5, daysInMonth: 30) == nil)
    }

    @Test func cumulativeSpendingAddsUpToTheMonthTotal() {
        let items = [tx(-1000, on: "2026-03-02"), tx(-500, on: "2026-03-02"), tx(-250, on: "2026-03-10"), tx(9999, on: "2026-03-03"), tx(-777, on: "2026-04-01")]
        let run = Aggregates.cumulativeSpending(monthPrefix: "2026-03", days: 31, items) { amount, _ in amount }
        #expect(run.count == 31)
        #expect(run[0] == 0)
        #expect(run[1] == 15)
        #expect(run[9] == 17.5)
        #expect(run[30] == 17.5)
        #expect(run == run.sorted())
        #expect(run.last == Aggregates.totals(items, monthPrefix: "2026-03") { amount, _ in amount }.spent)
    }
    private let convert: Aggregates.Convert = { amount, currency in currency == "USD" ? amount * 60 : amount }
    private var sample: [Tx] {
        [tx(-100_000), tx(-5_000, "USD", on: "2026-03-10"), tx(300_000, category: "Salario", merchant: "Empresa", on: "2026-03-01"), tx(-200_000, category: "Hogar", merchant: "Casa", on: "2026-02-20")]
    }

    @Test func totalsConvertAndSplitIncomeFromSpending() {
        let all = Aggregates.totals(sample, convert: convert)
        #expect(all == Aggregates.Totals(income: 3000, spent: 6000))
        let march = Aggregates.totals(sample, monthPrefix: "2026-03", convert: convert)
        #expect(march == Aggregates.Totals(income: 3000, spent: 4000))
    }

    @Test func emptyAndHugeInputs() {
        #expect(Aggregates.totals([], convert: convert) == Aggregates.Totals())
        let huge = [tx(-900_000_000_000), tx(-900_000_000_000), tx(900_000_000_000)]
        #expect(Aggregates.totals(huge, convert: convert) == Aggregates.Totals(income: 9_000_000_000, spent: 18_000_000_000))
    }

    @Test func refundsAreIncomeAndNeverReduceSpending() {
        // Documents current semantics: a refund is a positive transaction, not a negative expense.
        let items = [tx(-10_000), tx(4_000, merchant: "Refund")]
        #expect(Aggregates.totals(items, convert: convert) == Aggregates.Totals(income: 40, spent: 100))
    }

    @Test func rankingMergesCurrenciesAndBreaksTiesByName() {
        let byCategory = Aggregates.spentByCategory(sample, convert: convert)
        #expect(byCategory.map(\.name) == ["Alimentación", "Hogar"])
        #expect(byCategory.map(\.value) == [4000, 2000])
        let tied = Aggregates.spentByCategory([tx(-100, category: "B"), tx(-100, category: "A")], convert: convert)
        #expect(tied.map(\.name) == ["A", "B"])
        #expect(Aggregates.spentByMerchant(sample, convert: convert).first?.value == 4000)
    }

    @Test func budgetLineGroupsCategoriesWithinTheMonth() {
        let items = [tx(-1_000, category: "Hogar"), tx(-2_000, category: "Servicios"), tx(-4_000, category: "Hogar", on: "2026-02-01"), tx(-8_000, category: "Salud")]
        let value = Aggregates.spent(in: ["Hogar y servicios", "Hogar", "Servicios"], monthPrefix: "2026-03", items, convert: convert)
        #expect(value == 30)
    }

    @Test func monthlyTotalsGroupByMonth() {
        let months = Aggregates.monthlyTotals(sample, convert: convert)
        #expect(Set(months.keys) == ["2026-03", "2026-02"])
        #expect(months["2026-02"] == Aggregates.Totals(income: 0, spent: 2000))
    }

    @Test func savingsRateTruncatesTowardZeroAndNeedsIncome() {
        #expect(Aggregates.savingsRate(.init(income: 3000, spent: 4000)) == -33)
        #expect(Aggregates.savingsRate(.init(income: 1000, spent: 995)) == 0)
        #expect(Aggregates.savingsRate(.init(income: 1000, spent: 500)) == 50)
        #expect(Aggregates.savingsRate(.init(income: 0, spent: 500)) == nil)
    }

    @Test func spendingChangeNeedsAPreviousPeriod() {
        #expect(Aggregates.spendingChange(spent: 150, previous: 100) == 50)
        #expect(Aggregates.spendingChange(spent: 90, previous: 100) == -10)
        #expect(Aggregates.spendingChange(spent: 90, previous: 0) == nil)
    }

    @Test func userAmountsBecomeExactCents() {
        #expect(Cents.from(19.99) == 1999)
        #expect(Cents.from(0.29) == 29)
        #expect(Cents.from(4.35) == 435)
        #expect(Cents.from(-19.99) == -1999)
        // The old truncating conversion lost a cent here.
        #expect(Int(19.99 * 100) == 1998)
    }
}

struct PrivacyManifestTests {
    private func manifest() throws -> [String: Any] {
        let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        return try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
    }

    @Test func declaresNoTrackingAndUserDefaultsReason() throws {
        let plist = try manifest()
        #expect(plist["NSPrivacyTracking"] as? Bool == false)
        let apis = try #require(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        #expect(apis.count == 1)
        #expect(apis[0]["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults")
        #expect(apis[0]["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["CA92.1", "1C8F.1"])
    }

    @Test func collectedDataIsNeverUsedForTracking() throws {
        let types = try #require(try manifest()["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        #expect(!types.isEmpty)
        #expect(types.allSatisfy { $0["NSPrivacyCollectedDataTypeTracking"] as? Bool == false })
    }

    @Test func deviceIdSentWithDiagnosticsIsDeclaredAndNotLinked() throws {
        let types = try #require(try manifest()["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        let device = try #require(types.first { $0["NSPrivacyCollectedDataType"] as? String == "NSPrivacyCollectedDataTypeDeviceID" })
        #expect(device["NSPrivacyCollectedDataTypeLinked"] as? Bool == false)
        #expect(device["NSPrivacyCollectedDataTypePurposes"] as? [String] == ["NSPrivacyCollectedDataTypePurposeAnalytics"])
    }

    @Test func appRunsOnIPhoneOnly() {
        let families = Bundle.main.infoDictionary?["UIDeviceFamily"] as? [Int]
        #expect(families == [1])
    }
}

@MainActor
final class FakeRemote: RemoteSource {
    var isSignedIn = true
    var transactionsResult: [Tx] = []
    var goalsResult: [Goal] = []
    var accountsFail = false
    /// Runs while the transactions download is still in flight.
    var duringDownload: (() async -> Void)?
    struct Failure: Error {}
    func fetchUserEmail() async {}
    var sendOutcome: SupabaseClient.SendOutcome = .done
    /// Ids of every write sent, in order.
    var sent: [String] = []
    /// Runs once, while the first write is still in flight.
    var duringSend: (() async -> Void)?
    func send(_ op: PendingOp) async -> SupabaseClient.SendOutcome {
        sent.append(op.id)
        if let hook = duringSend { duringSend = nil; await hook() }
        return outcomeFor?(op) ?? sendOutcome
    }
    /// Decides the outcome per write when a test needs one write refused and its neighbours accepted.
    var outcomeFor: ((PendingOp) -> SupabaseClient.SendOutcome)?
    var downloads = 0
    func fetchTransactions() async throws -> [Tx] { downloads += 1; await duringDownload?(); return transactionsResult }
    func fetchAccounts() async throws -> [Account] { if accountsFail { throw Failure() }; return [] }
    func fetchDebts() async throws -> [Debt] { [] }
    func fetchGoals() async throws -> [Goal] { goalsResult }
    func fetchBudgets(month: String) async throws -> [BudgetRow] { [] }
    func fetchTransfers() async throws -> [Transfer] { [] }
    func fetchDebtPayments() async throws -> [DebtPayment] { [] }
    func fetchRecurring() async throws -> [RecurringItem] { [] }
    func fetchRules() async throws -> [TxRule] { [] }
    func fetchHouseholds() async throws -> [Household] { [] }
    func fetchMembers(householdId: String) async throws -> [HouseholdMember] { [] }
    func fetchSharedExpenses(householdId: String) async throws -> [SharedExpense] { [] }
    func fetchSettlements(householdId: String) async throws -> [Settlement] { [] }
    func fetchLoans() async throws -> [Loan] { [] }
    func fetchLoanRepayments() async throws -> [LoanRepayment] { [] }
}

@Suite(.serialized) @MainActor
struct SyncTests {
    private func makeStore(_ remote: FakeRemote, uid: String) -> Store {
        let store = Store()
        store.client.userId = uid
        store.client.accessToken = "unit-test-token"
        store.signedIn = true
        store.remote = remote
        return store
    }

    @Test func downloadReplacesLocalData() async {
        let remote = FakeRemote()
        remote.transactionsResult = [Tx(id: "s", merchant: "Server", category: "C", accountName: "A", amountCents: -500, currency: "DOP", occurredOn: "2026-01-01", reviewed: true, tags: nil)]
        let store = makeStore(remote, uid: "unit-test-sync-1")
        defer { store.signOutAll() }
        await store.load()
        #expect(store.transactions.map(\.merchant) == ["Server"])
        #expect(!store.syncFailed)
    }

    @Test func editMadeDuringDownloadIsNotOverwritten() async {
        let remote = FakeRemote()
        let store = makeStore(remote, uid: "unit-test-sync-2")
        defer { store.signOutAll() }
        remote.duringDownload = { await store.addGoal(name: "Typed while syncing", target: 10, current: 0) }
        await store.load()
        #expect(store.goals.map(\.name) == ["Typed while syncing"])
        #expect(store.pendingCount == 1)
    }

    @Test func failedFetchKeepsLocalDataAndFlagsTheSync() async {
        let remote = FakeRemote()
        remote.accountsFail = true
        let store = makeStore(remote, uid: "unit-test-sync-3")
        defer { store.signOutAll() }
        store.accounts = [Account(id: "a", name: "N", institution: "I", accountType: "checking", currency: "DOP", balanceCents: 100, lastFour: nil, origin: "manual")]
        await store.load()
        #expect(store.accounts.count == 1)
        #expect(store.syncFailed)
    }

    @Test func refusedWriteIsKeptNotDeletedAndSyncDoesNotWipeIt() async {
        let remote = FakeRemote()
        remote.sendOutcome = .rejected("400: null value in column fingerprint")
        let store = makeStore(remote, uid: "unit-test-sync-4")
        defer { store.signOutAll() }
        await store.addTransaction(merchant: "Salary", signedAmount: 1000, category: "Ingresos", account: "Cuenta", currency: "DOP", date: "2026-01-02", tags: [])
        await store.flushOutbox()
        #expect(store.pendingCount == 0)
        #expect(store.rejected.count == 1)
        #expect(store.rejected.first?.reason.hasPrefix("400") == true)

        await store.load()
        #expect(store.transactions.map(\.merchant) == ["Salary"])
        #expect(store.syncFailed)

        remote.sendOutcome = .done
        await store.retryRejected()
        #expect(store.rejected.isEmpty)
        #expect(store.pendingCount == 0)
        #expect(store.transactions.count == 1)
    }

    @Test func repeatingAnEntryCopiesItWithTodaysDate() async throws {
        let uid = "unit-test-sync-6"
        let store = makeStore(FakeRemote(), uid: uid)
        defer { store.signOutAll() }
        let original = Tx(id: "orig", merchant: "Cafe", category: "Café y snacks", accountName: "Cuenta", amountCents: -12_50, currency: "USD", occurredOn: "2026-01-02", reviewed: true, tags: ["Trabajo"], splits: [Split(category: "Café y snacks", amount: 12.5)])
        store.transactions = [original]
        let day = try #require(Fmt.day.date(from: "2026-06-15"))
        #expect(await store.repeatTransaction(original, on: day))
        #expect(store.transactions.count == 2)
        let copy = try #require(store.transactions.first)
        #expect(copy.id != "orig")
        #expect(copy.occurredOn == "2026-06-15")
        #expect(copy.amountCents == -1250 && copy.currency == "USD")
        #expect(copy.merchant == "Cafe" && copy.accountName == "Cuenta")
        #expect(copy.tags == ["Trabajo"] && copy.splits?.count == 1)
        #expect(store.transactions.last?.occurredOn == "2026-01-02")
        #expect(store.pendingCount == 1)
    }

    @Test func queuedTransactionCarriesAUniqueFingerprint() async {
        let uid = "unit-test-sync-5"
        let store = makeStore(FakeRemote(), uid: uid)
        defer { store.signOutAll() }
        await store.addTransaction(merchant: "Same", signedAmount: 50, category: "Ingresos", account: "Cuenta", currency: "DOP", date: "2026-01-02", tags: [])
        await store.addTransaction(merchant: "Same", signedAmount: 50, category: "Ingresos", account: "Cuenta", currency: "DOP", date: "2026-01-02", tags: [])
        let fingerprints: [String] = Persistence.loadOutbox(uid: uid).compactMap { op in
            guard let body = op.body, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
            return json["fingerprint"] as? String
        }
        #expect(fingerprints.count == 2)
        #expect(Set(fingerprints).count == 2)
        #expect(fingerprints.allSatisfy { $0.hasPrefix("native|") && $0.count <= 300 })
    }
}

@Suite
struct CatalogTests {
    @Test func namesAreUniqueAndKeepEveryLegacyName() {
        let names = Catalog.all.map(\.name)
        #expect(Set(names).count == names.count)
        for legacy in Catalog.legacyNames where legacy != "Transferencia" { #expect(Catalog.info(legacy) != nil, "missing \(legacy)") }
        #expect(categoryIcon("Hogar y servicios") == "bolt.fill")
        #expect(categoryIcon("Vida y ocio") == "sparkles")
    }

    @Test func budgetLinesKeepTheirOriginalGrouping() {
        #expect(Set(Catalog.budgetCategories(for: "Hogar y servicios")).isSuperset(of: ["Hogar y servicios", "Hogar", "Servicios"]))
        #expect(Set(Catalog.budgetCategories(for: "Vida y ocio")).isSuperset(of: ["Vida y ocio", "Entretenimiento"]))
        #expect(Catalog.budgetCategories(for: "Alimentación").contains("Alimentación"))
        // Shopping was never part of a budget line; it still is not.
        #expect(!Catalog.expense.contains { $0.budgetGroup != nil && ["Compras", "Ropa y calzado", "Electrónica"].contains($0.name) })
    }

    @Test func everyCategoryHasAnIconAndIncomeAndExpenseDoNotOverlap() {
        #expect(Catalog.all.allSatisfy { !$0.icon.isEmpty })
        #expect(Set(Catalog.expense.map(\.name)).isDisjoint(with: Catalog.income.map(\.name)))
        #expect(categoryIcon("Salario") == "banknote.fill")
        #expect(categoryIcon("Algo desconocido") == "tag.fill")
    }

    @Test func tagSuggestionsAreUniqueAndShort() {
        let tags = Catalog.tagSuggestions.flatMap(\.tags)
        #expect(Set(tags).count == tags.count)
        #expect(tags.allSatisfy { $0.count <= 40 })
    }
}

@Suite
struct QuickAddTests {
    private func tx(_ cents: Int, _ category: String) -> Tx {
        Tx(id: nil, merchant: "M", category: category, accountName: "A", amountCents: cents, currency: "DOP", occurredOn: "2026-03-05", reviewed: true, tags: nil)
    }

    @Test func iconActionsMapToIncomeOrExpense() {
        #expect(QuickActions.isIncome(QuickActions.expenseType) == false)
        #expect(QuickActions.isIncome(QuickActions.incomeType) == true)
        #expect(QuickActions.isIncome("something.else") == nil)
    }

    @Test func widgetLinksMapToIncomeOrExpense() throws {
        #expect(QuickActions.isIncome(url: try #require(URL(string: "cuadra://add/expense"))) == false)
        #expect(QuickActions.isIncome(url: try #require(URL(string: "cuadra://add/income"))) == true)
        #expect(QuickActions.isIncome(url: try #require(URL(string: "cuadra://add/other"))) == nil)
        #expect(QuickActions.isIncome(url: try #require(URL(string: "https://add/expense"))) == nil)
    }

    @Test func frequentCategoriesRankByCountThenName() {
        let items = [tx(-1, "Salidas"), tx(-1, "Salidas"), tx(-1, "Agua"), tx(-1, "Gas"), tx(-1, "Gas"), tx(-1, "Zeta"), tx(500, "Salario"), tx(500, "Salario"), tx(500, "Bono")]
        #expect(Catalog.frequent(items, income: false, limit: 3) == ["Gas", "Salidas", "Agua"])
        #expect(Catalog.frequent(items, income: true) == ["Salario", "Bono"])
        #expect(Catalog.frequent([], income: false).isEmpty)
    }
}
