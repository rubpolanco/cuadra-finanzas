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
