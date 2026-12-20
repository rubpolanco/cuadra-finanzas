import Foundation

/// Reads a free-text entry such as "Cena 1,250 con Visa". Pure: same rules the Add sheet has always used.
struct SmartEntry: Equatable {
    var hadNumber = false
    var amount: Double?
    var merchant: String?
    var account: String?
    var category: String?
    var isIncome: Bool?

    static func parse(_ text: String, accounts: [Account], isIncome: Bool, history: [Tx]) -> SmartEntry {
        var entry = SmartEntry()
        var rest = text
        if let range = text.range(of: "[0-9][0-9,.]*", options: .regularExpression) {
            let raw = String(text[range])
            entry.hadNumber = true
            // A sentence-ending dot or comma is not part of the number, and when both appear the last one is the decimal mark ("1.250,50").
            let digits = raw.trimmingCharacters(in: CharacterSet(charactersIn: ",."))
            let europeanStyle: Bool = { guard let comma = digits.lastIndex(of: ","), let dot = digits.lastIndex(of: ".") else { return false }; return comma > dot }()
            // A lone comma with one or two digits after it is a decimal mark ("12,50"); three digits after it is thousands ("1,250").
            let loneCommaDecimal = !digits.contains(".") && digits.filter { $0 == "," }.count == 1 && (1...2).contains(digits.split(separator: ",", omittingEmptySubsequences: false).last?.count ?? 0)
            let amount = Double((europeanStyle || loneCommaDecimal) ? digits.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") : digits.replacingOccurrences(of: ",", with: "")) ?? 0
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
}
