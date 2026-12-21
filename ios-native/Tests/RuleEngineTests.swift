import Testing
import Foundation
@testable import Cuadra

private func rule(_ id: String, _ text: String, _ category: String, kind: String? = nil, min: Int? = nil, max: Int? = nil, applies: String? = nil, priority: Int? = nil) -> TxRule {
    TxRule(id: id, merchantContains: text, category: category, accountName: nil, tags: nil, matchKind: kind, minCents: min, maxCents: max, appliesTo: applies, priority: priority)
}
private func tx(_ id: String?, _ merchant: String, _ category: String = "Otros gastos", _ cents: Int = -1000, splits: [Split]? = nil) -> Tx {
    Tx(id: id, merchant: merchant, category: category, accountName: "Test", amountCents: cents, currency: "DOP", occurredOn: "2026-01-05", reviewed: false, tags: nil, splits: splits)
}

struct RuleEngineTests {
    @Test func withoutPrioritiesTheFirstRuleInArrayOrderWins() {
        let rules = [rule("a", "ube", "Otros"), rule("b", "uber", "Transporte")]
        #expect(RuleEngine.firstMatch(merchant: "Uber Eats", cents: -100, account: "", rules: rules)?.rule.id == "a")
    }

    @Test func engineAgreesWithTheOldFirstWhereOnVariedData() {
        let texts = ["uber", "ube", "cafe", "café", "SUPER", "", "tienda x", "x", "net", "netflix"]
        let merchants = ["UBER Eats", "uber", "Café Sol", "cafe sol", "Supermercado", "Netflix mensual", "Tienda X Norte", "x", "", "Colmado", "NET"]
        var generator = SystemRandomNumberGenerator()
        for round in 0..<40 {
            let rules = (0..<(round % 6 + 1)).map { i in rule("r\(i)", texts.randomElement(using: &generator) ?? "x", "C\(i)") }
            for merchant in merchants {
                let old = rules.first(where: { merchant.lowercased().contains($0.merchantContains.lowercased()) })
                let new = RuleEngine.firstMatch(merchant: merchant, cents: -500, account: "", rules: rules)?.rule
                #expect(old?.id == new?.id)
            }
        }
    }

    @Test func higherPriorityBeatsArrayOrderAndTiesKeepArrayOrder() {
        let rules = [rule("a", "uber", "A"), rule("b", "uber", "B", priority: 5), rule("c", "uber", "C", priority: 5), rule("d", "uber", "D", priority: -1)]
        #expect(RuleEngine.compile(rules).map(\.rule.id) == ["b", "c", "a", "d"])
        #expect(RuleEngine.firstMatch(merchant: "Uber", cents: -1, account: "", rules: rules)?.rule.id == "b")
        // Same input, same answer every time.
        for _ in 0..<5 { #expect(RuleEngine.compile(rules).map(\.rule.id) == ["b", "c", "a", "d"]) }
    }

    @Test func startsWithNeedsThePrefix() {
        let rules = [rule("a", "uber", "T", kind: "startsWith")]
        #expect(RuleEngine.firstMatch(merchant: "Uber Eats", cents: -1, account: "", rules: rules) != nil)
        #expect(RuleEngine.firstMatch(merchant: "Pago Uber", cents: -1, account: "", rules: rules) == nil)
    }

    @Test func containsAnyTakesCommaSeparatedWords() {
        let rules = [rule("a", "uber, lyft ,", "T", kind: "containsAny")]
        #expect(RuleEngine.firstMatch(merchant: "LYFT ride", cents: -1, account: "", rules: rules)?.reason == "lyft")
        #expect(RuleEngine.firstMatch(merchant: "Taxi", cents: -1, account: "", rules: rules) == nil)
        #expect(RuleEngine.firstMatch(merchant: "x", cents: -1, account: "", rules: [rule("b", " , ", "T", kind: "containsAny")]) == nil)
    }

    @Test func amountRangeIsInclusiveOnTheSizeOfTheAmount() {
        let rules = [rule("a", "gym", "Salud", min: 1000, max: 5000)]
        func hit(_ cents: Int) -> Bool { RuleEngine.firstMatch(merchant: "Gym", cents: cents, account: "", rules: rules) != nil }
        #expect(hit(-1000)); #expect(hit(-5000)); #expect(hit(3000))
        #expect(!hit(-999)); #expect(!hit(-5001))
    }

    @Test func appliesToSeparatesExpenseFromIncome() {
        let expense = [rule("a", "uber", "T", applies: "expense")], income = [rule("b", "uber", "T", applies: "income")]
        #expect(RuleEngine.firstMatch(merchant: "Uber", cents: -100, account: "", rules: expense) != nil)
        #expect(RuleEngine.firstMatch(merchant: "Uber", cents: 100, account: "", rules: expense) == nil)
        #expect(RuleEngine.firstMatch(merchant: "Uber", cents: 100, account: "", rules: income) != nil)
        #expect(RuleEngine.firstMatch(merchant: "Uber", cents: -100, account: "", rules: income) == nil)
    }

    @Test func conflictsListSameTextWithDifferentCategoryThatCanOverlap() {
        let rules = [rule("a", "uber", "Transporte"), rule("b", "UBER", "Alimentación", priority: 1), rule("c", "uber", "Transporte"),
                     rule("d", "uber", "Salud", applies: "income"), rule("e", "uber", "Hogar", min: 1000, applies: "expense"), rule("f", "uber", "Vida y ocio", max: 999, applies: "expense")]
        let pairs = RuleEngine.conflicts(rules).map { "\($0.0.id ?? "")-\($0.1.id ?? "")" }
        #expect(pairs.contains("b-a"))
        #expect(pairs.contains("b-c"))
        #expect(!pairs.contains("a-c"))
        #expect(!pairs.contains("e-f") && !pairs.contains("f-e"))
        #expect(!pairs.contains { $0.contains("d") && $0.contains("e") })
    }

    @Test func previewListsOnlyRowsThatWouldChange() {
        let rules = [rule("a", "uber", "Transporte")]
        let divided = tx("t4", "Uber", splits: [Split(category: "A", amount: 5), Split(category: "B", amount: 5)])
        let rows = [tx("t1", "Uber trip"), tx("t2", "Uber trip", "Transporte"), tx("t3", "Colmado"), divided, tx(nil, "Uber local"), tx("t5", "uber home")]
        let changes = RuleEngine.preview(rules: rules, over: rows, skipping: ["t5"])
        #expect(changes.map { $0.tx.id } == ["t1"])
        #expect(changes.first?.newCategory == "Transporte")
    }

    @Test func previewIsFastOnTenThousandRows() {
        let rules = (0..<30).map { rule("r\($0)", "comercio\($0 * 7)", "C\($0)") }
        let rows = (0..<10_000).map { tx("t\($0)", "Comercio\($0 % 400) Sucursal Norte") }
        let start = ContinuousClock.now
        let changes = RuleEngine.preview(rules: rules, over: rows)
        let elapsed = ContinuousClock.now - start
        #expect(!changes.isEmpty)
        #expect(elapsed < .seconds(1))
    }
}

struct RuleDataTests {
    @Test func oldRuleJSONDecodesWithNoConditions() throws {
        let json = #"{"id":"r1","merchant_contains":"uber","category":"Transporte","account_name":null,"tags":["a"]}"#
        let decoded = try JSONDecoder().decode(TxRule.self, from: Data(json.utf8))
        #expect(decoded.matchKind == nil && decoded.minCents == nil && decoded.maxCents == nil && decoded.appliesTo == nil && decoded.priority == nil)
        #expect(RuleEngine.firstMatch(merchant: "Uber", cents: -1, account: "", rules: [decoded]) != nil)
    }

    @Test func newFieldsRoundTrip() throws {
        let original = rule("r1", "uber", "T", kind: "startsWith", min: 100, max: 900, applies: "expense", priority: 3)
        let back = try JSONDecoder().decode(TxRule.self, from: JSONEncoder().encode(original))
        #expect(back == original)
    }

    @Test func oldSnapshotAndBackupFilesStillDecode() throws {
        let snapshot = #"{"transactions":[],"accounts":[],"debts":[],"goals":[],"budgets":[],"transfers":[],"recurring":[],"rules":[{"id":"r1","merchant_contains":"uber","category":"T"}]}"#
        let backup = try #require(Backup.decode(Data(snapshot.utf8)))
        #expect(backup.rules.count == 1)
        #expect(backup.rules[0].priority == nil)
    }

    @Test func payloadOmitsTheNewKeysWhileTheFlagIsOff() {
        let r = rule("r1", "uber", "T", kind: "startsWith", min: 100, applies: "expense", priority: 3)
        #expect(RuleConditions.enabled == true)
        let off = RuleEngine.payload(r, uid: "u", enabled: false)
        for key in RuleConditions.keys { #expect(off[key] == nil) }
        #expect(off["merchant_contains"] as? String == "uber")
        let on = RuleEngine.payload(r, uid: "u", enabled: true)
        #expect(on["priority"] as? Int == 3)
        #expect(on["match_kind"] as? String == "startsWith")
        #expect(on["max_cents"] is NSNull)
    }

    @Test func backupUploadOmitsTheNewKeysUnlessEnabled() {
        var backup = Backup()
        backup.rules = [rule("r1", "uber", "T", priority: 3)]
        let off = backup.uploadBatches(uid: "u", ruleConditionsEnabled: false).first { $0.path == "/rest/v1/transaction_rules" }?.rows.first
        #expect(off?["priority"] == nil)
        let on = backup.uploadBatches(uid: "u", ruleConditionsEnabled: true).first { $0.path == "/rest/v1/transaction_rules" }?.rows.first
        #expect(on?["priority"] as? Int == 3)
    }

    @Test func downloadKeepsLocalConditionsWhileTheFlagIsOff() {
        let server = [TxRule(id: "r1", merchantContains: "uber", category: "T", accountName: nil, tags: nil)]
        let local = [rule("r1", "uber", "T", kind: "startsWith", priority: 4)]
        let merged = RuleEngine.keepingLocalConditions(server: server, local: local, enabled: false)
        #expect(merged[0].priority == 4 && merged[0].matchKind == "startsWith")
        #expect(RuleEngine.keepingLocalConditions(server: server, local: local, enabled: true)[0].priority == nil)
    }
}
