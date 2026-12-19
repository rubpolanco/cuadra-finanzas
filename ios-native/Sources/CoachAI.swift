import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Optional friendlier wording from Apple's on-device model. The rules decide what to say and the model only rephrases it.
/// Everywhere the model is missing, off or unsure, the rule text is used as is.
enum CoachAI {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    /// Rephrased detail line per tip id. Empty when the model is unavailable.
    static func rewrite(_ tips: [Coach.Tip]) async -> [String: String] {
        #if canImport(FoundationModels)
        guard isAvailable else { return [:] }
        var result: [String: String] = [:]
        for tip in tips {
            if Task.isCancelled { break }
            do {
                let session = LanguageModelSession(instructions: "You write one short, warm sentence for a personal finance app. Keep every number and name exactly as given. Do not add facts, numbers or advice. Answer in the same language as the input.")
                let text = try await session.respond(to: tip.detail).content.trimmingCharacters(in: .whitespacesAndNewlines)
                if numbersPreserved(source: tip.detail, rewritten: text) { result[tip.id] = text }
            } catch { continue }
        }
        return result
        #else
        return [:]
        #endif
    }

    /// The rewrite may not invent or drop figures: its numbers must equal the source numbers.
    static func numbersPreserved(source: String, rewritten: String) -> Bool {
        func numbers(_ text: String) -> Set<String> {
            var found = Set<String>()
            var rest = Substring(text)
            while let range = rest.range(of: "[0-9][0-9,.]*", options: .regularExpression) {
                var token = String(rest[range])
                while let last = token.last, last == "." || last == "," { token.removeLast() }
                found.insert(token)
                rest = rest[range.upperBound...]
            }
            return found
        }
        return !rewritten.isEmpty && numbers(source) == numbers(rewritten)
    }
}
