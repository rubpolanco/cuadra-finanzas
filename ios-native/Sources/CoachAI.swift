import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Optional friendlier wording from Apple's on-device model. The rules decide what to say and the model only rephrases it.
/// Everywhere the model is missing, off or unsure, the rule text is used as is.
enum CoachAI {
    enum Status: Equatable { case available, notEnabled, notReady, unsupported, needsNewerSystem }

    static var status: Status {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *) else { return .needsNewerSystem }
        switch SystemLanguageModel.default.availability {
        case .available: return .available
        case .unavailable(.appleIntelligenceNotEnabled): return .notEnabled
        case .unavailable(.modelNotReady): return .notReady
        case .unavailable: return .unsupported
        }
        #else
        return .unsupported
        #endif
    }

    static var isAvailable: Bool { status == .available }

    /// What to tell the user when the model cannot run, naming the one thing they can do about it.
    static var unavailableMessage: String {
        switch status {
        case .available: return ""
        case .notEnabled: return tr("Activa Apple Intelligence en Ajustes.")
        case .notReady: return tr("El modelo se está descargando. Inténtalo en un rato.")
        case .unsupported: return tr("Este iPhone no es compatible con Apple Intelligence.")
        case .needsNewerSystem: return tr("Necesita iOS 26 y Apple Intelligence.")
        }
    }

    /// Rephrased detail line per tip id. Empty when the model is unavailable.
    static func rewrite(_ tips: [Coach.Tip]) async -> [String: String] {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), isAvailable else { return [:] }
        var result: [String: String] = [:]
        for tip in tips {
            if Task.isCancelled { break }
            do {
                let session = LanguageModelSession(instructions: "You write one short, warm sentence for a personal finance app. Keep every number and name exactly as given. Do not add facts, numbers or advice. Answer in the same language as the input.")
                let text = try await session.respond(to: tip.detail).content.trimmingCharacters(in: .whitespacesAndNewlines)
                if numbersPreserved(source: tip.detail, rewritten: text) { result[tip.id] = text }
            } catch {
                Diagnostics.shared.record("ai_error", ["feature": "coach", "error": String(describing: type(of: error))])
                continue
            }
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
