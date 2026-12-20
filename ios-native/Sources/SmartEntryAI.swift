import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct ParsedEntry {
    @Guide(description: "The amount as a positive number. Use 0 when the text has no amount.")
    var amount: Double
    @Guide(description: "Short merchant or description, without the amount or the account.")
    var merchant: String
    @Guide(description: "Exactly one category name from the allowed list.")
    var category: String
    @Guide(description: "True when money came in, false when it was spent.")
    var isIncome: Bool
    @Guide(description: "The account or bank the user named. Empty when none.")
    var account: String
}
#endif

/// Understands free text such as "pagué la luz 2,300 con el Popular" with Apple's on-device model.
/// The rule parser always runs first; the model only refines it, and its answer is checked before it is used.
@MainActor
enum SmartEntryAI {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    static func parse(_ text: String, accounts: [Account], rule: SmartEntry) async -> SmartEntry? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), isAvailable else { return nil }
        let expense = Catalog.expense.map(\.name).joined(separator: ", ")
        let income = Catalog.income.map(\.name).joined(separator: ", ")
        let instructions = "You read one short note about a money movement written in Spanish or English. Extract the amount, merchant, category, direction and account. Expense categories: \(expense). Income categories: \(income). Never invent an amount."
        do {
            let session = LanguageModelSession(instructions: instructions)
            let result = try await session.respond(to: text, generating: ParsedEntry.self).content
            return merge(rule: rule, amount: result.amount, merchant: result.merchant, category: result.category, isIncome: result.isIncome, account: result.account, accounts: accounts)
        } catch {
            Diagnostics.shared.record("ai_error", ["feature": "smart_entry", "error": String(describing: type(of: error))])
            return nil
        }
        #else
        return nil
        #endif
    }

    /// Combines a model answer with the rule result. Nil when the answer is not trustworthy.
    static func merge(rule: SmartEntry, amount: Double, merchant: String, category: String, isIncome: Bool, account: String, accounts: [Account]) -> SmartEntry? {
        guard amount > 0, amount.isFinite else { return nil }
        if let ruleAmount = rule.amount, abs(ruleAmount - amount) > 0.005 { return nil }
        var entry = rule
        entry.hadNumber = true
        entry.amount = amount
        let name = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { entry.merchant = name }
        // Only ever turn income on; an expense answer must not flip an income entry.
        if isIncome { entry.isIncome = true }
        let valid = Set((entry.isIncome == true ? Catalog.income : Catalog.expense).map(\.name))
        if valid.contains(category) { entry.category = category }
        if let label = QuickLog.pick(account, from: accounts) { entry.account = label }
        return entry
    }
}
