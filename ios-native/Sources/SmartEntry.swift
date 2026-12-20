import Foundation

/// Reads a free-text entry such as "Cena 1,250 con Visa". Pure: same rules the Add sheet has always used.
struct SmartEntry: Equatable {
    var hadNumber = false
    var amount: Double?
    var merchant: String?
    var account: String?
    var category: String?
    var isIncome: Bool?

    /// The decimal mark of the app language and country, which decides how an ambiguous "12.500" or "1,250" is read.
    static var appDecimalSeparator: Character { AppLocale.current.decimalSeparator?.first ?? "." }

    static func parse(_ text: String, accounts: [Account], isIncome: Bool, history: [Tx], decimalSeparator: Character = SmartEntry.appDecimalSeparator) -> SmartEntry {
        var entry = SmartEntry()
        var rest = text
        if let range = text.range(of: "[0-9][0-9,.]*", options: .regularExpression) {
            let raw = String(text[range])
            entry.hadNumber = true
            let amount = Self.amount(from: raw, decimalSeparator: decimalSeparator)
            if amount > 0 { entry.amount = amount }
            rest = text.replacingOccurrences(of: raw, with: " ")
        }
        // Whole words only: "en" must not cut "Cena" into "C a".
        for word in ["con", "desde", "en", "ayer", "hoy", "por", "visa", "popular", "bhd", "efectivo"] { rest = rest.replacingOccurrences(of: "\\b\(word)\\b", with: " ", options: [.caseInsensitive, .regularExpression]) }
        let merchantText = rest.split(separator: " ").joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if !merchantText.isEmpty { entry.merchant = merchantText.prefix(1).uppercased() + merchantText.dropFirst() }
        let lower = text.lowercased()
        func label(_ match: (Account) -> Bool) -> String? { accounts.first(where: match).map { "\($0.institution) · \($0.name)" } }
        if lower.contains("popular") { entry.account = label { $0.institution.lowercased().contains("popular") } }
        else if lower.contains("bhd") { entry.account = label { $0.institution.lowercased().contains("bhd") } }
        else if lower.contains("visa") { entry.account = label { $0.name.lowercased().contains("visa") || $0.institution.lowercased().contains("visa") } }
        if lower.contains("uber") || lower.contains("taxi") || lower.contains("combustible") || lower.contains("gasolina") { entry.category = "Transporte" }
        else if lower.contains("super") || lower.contains("comida") || lower.contains("cena") || lower.contains("almuerzo") || lower.contains("desayuno") { entry.category = "Alimentación" }
        else if lower.contains("farmacia") || lower.contains("salud") || lower.contains("médico") { entry.category = "Salud" }
        else if lower.contains("cobré") || lower.contains("cobre") || lower.contains("ingreso") || lower.contains("nómina") || lower.contains("nomina") || lower.contains("me pagaron") { entry.category = "Ingresos"; entry.isIncome = true }
        else if let learned = Learner.suggest(merchant: merchantText, income: isIncome, history: history) { entry.category = learned.category }
        return entry
    }
    /// The number in a typed amount such as "1,250", "12.50" or "1.250,50". Pure: `decimalSeparator` is the locale's mark.
    /// A trailing dot or comma is punctuation. When both marks appear the last one is the decimal. A mark that repeats is thousands.
    /// A lone mark with one or two digits after it is decimal. With exactly three digits after it, it is decimal only if it is the
    /// locale's own mark ("12.500" is 12.5 where the dot is decimal and 12500 where the comma is); otherwise thousands.
    static func amount(from raw: String, decimalSeparator: Character) -> Double {
        let text = raw.trimmingCharacters(in: CharacterSet(charactersIn: ",."))
        func lone(_ mark: Character, at index: String.Index) -> Bool {
            guard text.filter({ $0 == mark }).count == 1 else { return false }
            switch text[text.index(after: index)...].count {
            case ...2: return true
            case 3: return mark == decimalSeparator
            default: return mark == "."
            }
        }
        let decimalMark: Character?
        switch (text.lastIndex(of: ","), text.lastIndex(of: ".")) {
        case let (comma?, dot?): decimalMark = comma > dot ? "," : "."
        case let (comma?, nil): decimalMark = lone(",", at: comma) ? "," : nil
        case let (nil, dot?): decimalMark = lone(".", at: dot) ? "." : nil
        default: decimalMark = nil
        }
        var normalized = ""; var marked = false
        for ch in text { if ch.isNumber { normalized.append(ch) } else if ch == decimalMark, !marked { normalized.append("."); marked = true } }
        return Double(normalized) ?? 0
    }
}
