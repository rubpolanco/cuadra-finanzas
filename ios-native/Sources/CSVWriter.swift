import Foundation

/// RFC 4180 CSV text. Pure: rows in, one string out.
enum CSVWriter {
    static let bom = "\u{FEFF}"

    /// Quotes a field that holds a comma, a quote or a line break, and doubles the quotes inside it.
    /// With `spreadsheetSafe`, text that a spreadsheet would run as a formula (starts with = + - @, a tab or a return)
    /// gets an apostrophe in front. Plain numbers such as -19.99 are left alone.
    static func field(_ value: String, spreadsheetSafe: Bool = false) -> String {
        var text = value
        if spreadsheetSafe, let first = text.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first), !isPlainNumber(text) { text = "'" + text }
        // Scalars, not Characters: "\r\n" is a single Character in Swift.
        guard text.unicodeScalars.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func document(_ rows: [[String]], lineEnding: String = "\r\n", withBOM: Bool = false, spreadsheetSafe: Bool = false) -> String {
        let body = rows.map { $0.map { field($0, spreadsheetSafe: spreadsheetSafe) }.joined(separator: ",") }.joined(separator: lineEnding)
        return (withBOM ? bom : "") + body
    }

    /// Whole cents as a decimal string without Double: -1999 gives "-19.99".
    static func decimal(cents: Int) -> String {
        let magnitude = cents.magnitude
        return (cents < 0 ? "-" : "") + "\(magnitude / 100)." + (magnitude % 100 < 10 ? "0" : "") + "\(magnitude % 100)"
    }

    private static func isPlainNumber(_ text: String) -> Bool {
        text.count > 1 && Double(text) != nil && text.allSatisfy { "0123456789.-+".contains($0) }
    }
}

/// How one transaction splits across categories, in whole cents.
enum TxParts {
    /// One part per split, summing exactly to the size of the transaction. No splits, or splits that miss the total
    /// by more than one cent, give a single part in `tx.category` (what the aggregates already do).
    static func parts(_ tx: Tx) -> [(category: String, cents: Int)] {
        let total = abs(tx.amountCents)
        guard let splits = tx.splits, !splits.isEmpty else { return [(tx.category, total)] }
        var parts = splits.map { (category: $0.category, cents: Cents.from($0.amount)) }
        let gap = total - parts.reduce(0) { $0 + $1.cents }
        guard abs(gap) <= 1, parts.allSatisfy({ $0.cents >= 0 }) else { return [(tx.category, total)] }
        parts[parts.count - 1].cents += gap
        return parts
    }
}
