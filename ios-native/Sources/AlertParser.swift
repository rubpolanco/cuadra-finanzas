import Foundation

/// Reads a pasted card or bank alert text into an amount, currency, merchant, card digits and date.
/// Works on the text only: no mail access, no bank login.
enum AlertParser {
    struct Result: Equatable {
        var cents: Int?
        var currency: String?
        var merchant: String?
        var last4: String?
        var date: String?
        var isIncome = false
    }

    private static let incomeWords = ["deposit", "depósito", "deposito", "recibiste", "received", "credited", "acreditad", "abono", "refund", "reembolso"]
    private static let symbols: [Character: String] = ["€": "EUR", "£": "GBP"]
    private static let notMerchant: Set<String> = ["tu", "su", "your", "my", "the", "la", "el", "mi", "this", "esta"]

    static func parse(_ text: String) -> Result {
        var r = Result()
        let lower = text.lowercased()
        r.isIncome = incomeWords.contains { lower.contains($0) }
        r.last4 = firstGroup(#"(?i)(?:[*x•]{2,}\s?|(?:ending in|ending|terminada en|terminado en|termina en)\s+)(\d{4})\b"#, in: text)
        var body = text
        for pattern in [#"(?i)[*x•]{2,}\s?\d{4}"#, #"(?i)(?:ending in|ending|terminada en|terminado en|termina en)\s+\d{4}"#] {
            body = body.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        r.date = isoDate(in: body)
        body = body.replacingOccurrences(of: #"\d{1,4}[/\-.]\d{1,2}[/\-.]\d{1,4}"#, with: " ", options: .regularExpression)
        let money = amount(in: body)
        r.cents = money?.cents
        r.currency = money?.currency
        r.merchant = merchant(in: body)
        return r
    }

    private static func amount(in text: String) -> (cents: Int, currency: String?)? {
        let codes = Set(Locale.commonISOCurrencyCodes)
        if let m = groups(#"([$€£]|\b[A-Z]{3}\b)\s?(-?\d[\d.,]*\d|\d)"#, in: text).first(where: { $0[0].first == "$" || symbols[$0[0].first!] != nil || codes.contains($0[0]) }),
           let cents = BankImport.parseAmount(m[1]), cents > 0 {
            return (cents, symbols[m[0].first!] ?? (m[0] == "$" ? nil : m[0]))
        }
        if let m = groups(#"(\d[\d.,]*\d|\d)\s?(\b[A-Z]{3}\b)"#, in: text).first(where: { codes.contains($0[1]) }),
           let cents = BankImport.parseAmount(m[0]), cents > 0 { return (cents, m[1]) }
        if let token = groups(#"(\d[\d.,]*[.,]\d{2})\b"#, in: text).first?[0], let cents = BankImport.parseAmount(token), cents > 0 { return (cents, nil) }
        return nil
    }

    private static func merchant(in text: String) -> String? {
        let pattern = #"(?i)\b(?:en|at|in|comercio|merchant|from)\b\s*:?\s+(\p{L}[^\n.,;]{2,39}?)(?=\s+(?:on|el|con|with|for|por|using|usando|a las)\b|[.,;\n]|$)"#
        for m in groups(pattern, in: text) {
            let name = m[0].trimmingCharacters(in: .whitespaces)
            guard let first = name.split(separator: " ").first?.lowercased(), !notMerchant.contains(first) else { continue }
            return name
        }
        return nil
    }

    private static func isoDate(in text: String) -> String? {
        for m in groups(#"(\d{1,4}[/\-.]\d{1,2}[/\-.]\d{1,4})"#, in: text) {
            if let iso = BankImport.parseDate(m[0]) { return iso }
        }
        return nil
    }

    private static func groups(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { m in
            (1..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
        }
    }
    private static func firstGroup(_ pattern: String, in text: String) -> String? { groups(pattern, in: text).first?.first }
}
