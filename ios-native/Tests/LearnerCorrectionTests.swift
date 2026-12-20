import Testing
import Foundation
@testable import Cuadra

private func tx(_ merchant: String, _ category: String, _ cents: Int = -1000) -> Tx {
    Tx(id: UUID().uuidString, merchant: merchant, category: category, accountName: "Test", amountCents: cents, currency: "DOP", occurredOn: "2026-01-05", reviewed: true, tags: nil)
}

/// The suggestion algorithm as it was before corrections existed, kept here to prove nothing moved.
private func legacySuggest(merchant: String, income: Bool, history: [Tx]) -> Learner.Suggestion? {
    func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
    func tokens(_ s: String) -> [String] { fold(s).split { !$0.isLetter }.map(String.init).filter { $0.count >= 3 } }
    func norm(_ s: String) -> String { fold(s).trimmingCharacters(in: .whitespacesAndNewlines) }
    func top<N: Comparable>(_ counts: [String: N]) -> (name: String, value: N)? { counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.first.map { ($0.key, $0.value) } }
    let wanted = Set(tokens(merchant))
    guard !wanted.isEmpty else { return nil }
    let key = norm(merchant)
    var exact: [String: Int] = [:]
    var perToken: [String: [String: Int]] = [:]
    for t in history where (t.amountCents > 0) == income {
        if norm(t.merchant) == key { exact[t.category, default: 0] += 1 }
        for token in Set(tokens(t.merchant)) where wanted.contains(token) { perToken[token, default: [:]][t.category, default: 0] += 1 }
    }
    if let best = top(exact) { return Learner.Suggestion(category: best.name, confidence: 1) }
    var score: [String: Double] = [:]
    var support = 0
    for counts in perToken.values { support += counts.values.reduce(0, +); for (c, n) in counts { score[c, default: 0] += Double(n) } }
    let sum = score.values.reduce(0, +)
    guard support >= 2, sum > 0, let best = top(score) else { return nil }
    let confidence = best.value / sum
    return confidence >= 0.6 ? Learner.Suggestion(category: best.name, confidence: confidence) : nil
}

struct LearnerCorrectionTests {
    @Test func withoutCorrectionsResultsMatchTheOldAlgorithm() {
        let merchants = ["Cafe Sol", "Café Sol Norte", "Colmado Pepe", "Colmado Ana", "Gym Norte", "Tienda Sol", "Uber", "Uber Eats", "Pago Netflix", "x"]
        let categories = ["Alimentación", "Hogar", "Salud", "Transporte"]
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<60 {
            let history = (0..<Int.random(in: 0...14, using: &generator)).map { _ in tx(merchants.randomElement(using: &generator) ?? "x", categories.randomElement(using: &generator) ?? "Hogar", Bool.random(using: &generator) ? -500 : 500) }
            for merchant in merchants + ["Sol", "Norte Sol", "Otro lugar"] {
                for income in [false, true] {
                    let old = legacySuggest(merchant: merchant, income: income, history: history)
                    #expect(Learner.suggest(merchant: merchant, income: income, history: history) == old)
                    #expect(Learner.suggest(merchant: merchant, income: income, history: history, corrections: CorrectionLog()) == old)
                }
            }
        }
    }

    @Test func oneCorrectionOutweighsPastEntries() {
        // Three old entries say Alimentación; the row was just corrected to Vida y ocio.
        let history = [tx("Cafe Sol", "Alimentación"), tx("Cafe Sol", "Alimentación"), tx("Cafe Sol", "Alimentación"), tx("Cafe Sol", "Vida y ocio")]
        #expect(Learner.suggest(merchant: "cafe sol", income: false, history: history)?.category == "Alimentación")
        var log = CorrectionLog()
        log.record(merchant: "Cafe Sol", from: "Alimentación", to: "Vida y ocio", txId: "x", at: "d")
        #expect(Learner.suggest(merchant: "cafe sol", income: false, history: history, corrections: log)?.category == "Vida y ocio")
    }

    @Test func guessesCarryWhereTheyCameFrom() {
        let history = [tx("Cafe Sol", "Alimentación"), tx("Cafe Sol", "Alimentación"), tx("Cafe Sol", "Vida y ocio")]
        let rules = [TxRule(id: "r", merchantContains: "cafe", category: "Hogar", accountName: nil, tags: nil)]
        let plain = Learner.suggestTop(merchant: "Cafe Sol", income: false, history: history)
        #expect(plain.map(\.category) == ["Alimentación", "Vida y ocio"])
        #expect(plain.allSatisfy { $0.source == .history })
        let withRule = Learner.suggestTop(merchant: "Cafe Sol", income: false, history: history, rules: rules)
        #expect(withRule.map(\.category) == ["Hogar", "Alimentación"])
        #expect(withRule.map(\.source) == [.rule, .history])
        var log = CorrectionLog()
        log.record(merchant: "Cafe Sol", from: "Alimentación", to: "Vida y ocio", txId: "x", at: "d")
        let learned = Learner.suggestTop(merchant: "Cafe Sol", income: false, history: history, corrections: log)
        #expect(learned.first == Learner.Guess(category: "Vida y ocio", confidence: 1, source: .learned))
        #expect(learned.count == 2)
    }

    @Test func topGuessAgreesWithSuggestAndNeverRepeatsACategory() {
        let history = [tx("Colmado Pepe", "Alimentación"), tx("Colmado Ana", "Alimentación"), tx("Colmado Luis", "Hogar")]
        let top = Learner.suggestTop(merchant: "Colmado Nuevo", income: false, history: history)
        #expect(top.first?.category == Learner.suggest(merchant: "Colmado Nuevo", income: false, history: history)?.category)
        #expect(Set(top.map(\.category)).count == top.count)
        #expect(Learner.suggestTop(merchant: "", income: false, history: history).isEmpty)
        #expect(Learner.suggestTop(merchant: "Colmado Nuevo", income: false, history: history, limit: 1).count == 1)
    }

    @Test func ruleOfferNeedsTwoSameCorrectionsAndNoRuleYet() {
        var log = CorrectionLog()
        log.record(merchant: "Uber Eats", from: "A", to: "Transporte", txId: "1", at: "d")
        #expect(Learner.ruleOffer(merchant: "Uber Eats", category: "Transporte", corrections: log, rules: []) == nil)
        log.record(merchant: "UBER EATS", from: "B", to: "Transporte", txId: "2", at: "d")
        #expect(Learner.ruleOffer(merchant: "Uber Eats", category: "Transporte", corrections: log, rules: []) == "uber eats")
        #expect(Learner.ruleOffer(merchant: "Uber Eats", category: "Hogar", corrections: log, rules: []) == nil)
        let rule = TxRule(id: "r", merchantContains: "uber", category: "Transporte", accountName: nil, tags: nil)
        #expect(Learner.ruleOffer(merchant: "Uber Eats", category: "Transporte", corrections: log, rules: [rule]) == nil)
    }
}

@Suite(.serialized) @MainActor
struct RuleOfferStoreTests {
    @Test func secondSameCorrectionOffersARuleAndOneTapCreatesIt() async {
        let store = Store(); store.isDemo = true
        store.transactions = [tx("Uber Eats", "Otros gastos"), tx("Uber Eats", "Otros gastos")]
        for index in 0..<2 {
            let row = store.transactions[index]
            await store.editTransaction(row, merchant: row.merchant, cents: row.amountCents, category: "Transporte", account: row.accountName, date: row.occurredOn, tags: [], reviewed: true)
            if index == 0 { #expect(store.ruleOffer == nil) }
        }
        #expect(store.ruleOffer == RuleOffer(merchant: "uber eats", category: "Transporte"))
        await store.acceptRuleOffer()
        #expect(store.ruleOffer == nil)
        #expect(store.rules.map(\.merchantContains) == ["uber eats"])
        #expect(store.rules.first?.category == "Transporte")
    }
}
