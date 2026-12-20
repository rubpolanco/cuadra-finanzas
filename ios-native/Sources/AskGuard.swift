import Foundation

/// Checks a model's wording against what the tools returned. Pure, so it runs in tests.
enum AskGuard {
    /// Every figure in the text, trailing punctuation removed ("1,250.50." becomes "1,250.50").
    static func numbers(in text: String) -> Set<String> {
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

    /// True when the answer is not empty and every figure in it appears in `sources` (tool outputs and the question).
    /// An answer that adds, recomputes or reformats a number fails, and the caller shows the rule-based answer instead.
    static func isGrounded(_ answer: String, sources: [String]) -> Bool {
        guard !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        var allowed = Set<String>()
        for source in sources { allowed.formUnion(numbers(in: source)) }
        return numbers(in: answer).isSubset(of: allowed)
    }
}
