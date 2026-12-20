import Foundation

/// Reads a bank statement (CSV or OFX/QFX) into plain rows. Pure: no store, no files, so every format can be tested.
enum BankImport {
    struct Row: Equatable {
        let date: String          // yyyy-MM-dd
        let merchant: String
        let cents: Int            // negative is money out
        var fingerprint: String
    }

    struct Parsed: Equatable {
        var rows: [Row] = []
        /// Lines that had content but no readable date or amount.
        var unreadable = 0
        var truncated = false
    }

    enum Failure: Error, Equatable { case empty, noColumns }

    static let maxRows = 2_000

    static func parse(_ text: String, flipSigns: Bool = false) throws -> Parsed {
        let clean = text.replacingOccurrences(of: "\u{FEFF}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw Failure.empty }
        var parsed: Parsed
        if clean.range(of: "<STMTTRN>", options: .caseInsensitive) != nil { parsed = parseOFX(clean) } else { parsed = try parseCSV(clean) }
        if flipSigns { parsed.rows = parsed.rows.map { Row(date: $0.date, merchant: $0.merchant, cents: -$0.cents, fingerprint: "") } }
        if parsed.rows.count > maxRows { parsed.rows = Array(parsed.rows.prefix(maxRows)); parsed.truncated = true }
        parsed.rows = fingerprinted(parsed.rows)
        return parsed
    }

    // MARK: Duplicates

    /// Rows not already in `existing` (same day, amount and description), plus how many were skipped.
    /// Counts occurrences, so two identical purchases on one day stay two unless both already exist.
    static func removingKnown(_ rows: [Row], existing: [(date: String, cents: Int, merchant: String)]) -> (fresh: [Row], duplicates: Int) {
        var known: [String: Int] = [:]
        for item in existing { known[key(item.date, item.cents, item.merchant), default: 0] += 1 }
        var fresh: [Row] = []; var duplicates = 0
        for row in rows {
            let k = key(row.date, row.cents, row.merchant)
            if let left = known[k], left > 0 { known[k] = left - 1; duplicates += 1 } else { fresh.append(row) }
        }
        return (fresh, duplicates)
    }

    private static func key(_ date: String, _ cents: Int, _ merchant: String) -> String { "\(date)|\(cents)|\(merchant.lowercased().trimmingCharacters(in: .whitespaces))" }

    /// Same file, same fingerprints, so the server's unique key stops a re-import from doubling rows.
    private static func fingerprinted(_ rows: [Row]) -> [Row] {
        var seen: [String: Int] = [:]
        return rows.map { row in
            let k = key(row.date, row.cents, row.merchant)
            let n = seen[k, default: 0]; seen[k] = n + 1
            var copy = row; copy.fingerprint = "import|\(k)|\(n)"
            return copy
        }
    }

    // MARK: OFX

    private static func parseOFX(_ text: String) -> Parsed {
        var parsed = Parsed()
        for block in text.components(separatedBy: "<STMTTRN>").dropFirst() {
            let body = block.components(separatedBy: "</STMTTRN>")[0]
            func tag(_ name: String) -> String? {
                guard let range = body.range(of: "<\(name)>", options: .caseInsensitive) else { return nil }
                let value = body[range.upperBound...].prefix { $0 != "<" && $0 != "\n" && $0 != "\r" }
                return value.trimmingCharacters(in: .whitespaces)
            }
            guard let rawDate = tag("DTPOSTED"), let date = parseDate(String(rawDate.prefix(8))), let amount = tag("TRNAMT").flatMap(parseAmount) else { parsed.unreadable += 1; continue }
            parsed.rows.append(Row(date: date, merchant: cleaned(tag("NAME") ?? tag("MEMO") ?? ""), cents: amount, fingerprint: ""))
        }
        return parsed
    }

    // MARK: CSV

    private struct Columns { var date = -1, text = -1, amount = -1, debit = -1, credit = -1 }

    private static func parseCSV(_ text: String) throws -> Parsed {
        let records = split(text, delimiter: delimiter(of: text)).filter { $0.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
        guard let header = records.first else { throw Failure.empty }
        let cols = columns(header)
        guard cols.date >= 0, cols.amount >= 0 || cols.debit >= 0 || cols.credit >= 0 else { throw Failure.noColumns }
        var parsed = Parsed()
        for record in records.dropFirst() {
            func cell(_ i: Int) -> String { i >= 0 && i < record.count ? record[i].trimmingCharacters(in: .whitespaces) : "" }
            guard let date = parseDate(cell(cols.date)) else { parsed.unreadable += 1; continue }
            var cents: Int?
            if cols.amount >= 0, !cell(cols.amount).isEmpty { cents = parseAmount(cell(cols.amount)) }
            else {
                let out = parseAmount(cell(cols.debit)).map { -abs($0) }
                let into = parseAmount(cell(cols.credit)).map { abs($0) }
                // Some banks print 0.00 in the unused column.
                if let out, out != 0 { cents = out } else if let into, into != 0 { cents = into } else { cents = out ?? into }
            }
            guard let value = cents else { parsed.unreadable += 1; continue }
            parsed.rows.append(Row(date: date, merchant: cleaned(cell(cols.text)), cents: value, fingerprint: ""))
        }
        return parsed
    }

    private static func columns(_ header: [String]) -> Columns {
        var cols = Columns()
        for (i, raw) in header.enumerated() {
            let name = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            func has(_ words: [String]) -> Bool { words.contains { name.contains($0) } }
            if cols.date < 0, has(["fecha", "date"]) { cols.date = i }
            else if cols.debit < 0, has(["debito", "debit", "retiro", "cargo", "withdrawal"]) { cols.debit = i }
            else if cols.credit < 0, has(["credito", "credit", "deposito", "abono", "deposit"]) { cols.credit = i }
            else if cols.amount < 0, has(["monto", "amount", "importe", "valor"]) { cols.amount = i }
            else if cols.text < 0, has(["descripcion", "description", "concepto", "detalle", "comercio", "merchant", "memo", "payee", "beneficiario"]) { cols.text = i }
        }
        return cols
    }

    private static func delimiter(of text: String) -> Character {
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        var counts: [Character: Int] = [",": 0, ";": 0, "\t": 0]
        var quoted = false
        for ch in first { if ch == "\"" { quoted.toggle() } else if !quoted, counts[ch] != nil { counts[ch]! += 1 } }
        return counts.max { $0.value < $1.value }.flatMap { $0.value > 0 ? $0.key : nil } ?? ","
    }

    /// Fields with quotes, doubled quotes and line breaks inside them.
    static func split(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []; var row: [String] = []; var field = ""; var quoted = false
        let chars = Array(text); var i = 0
        while i < chars.count {
            let ch = chars[i]
            if quoted {
                if ch == "\"" { if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false } }
                else { field.append(ch) }
            } else if ch == "\"" { quoted = true }
            else if ch == delimiter { row.append(field); field = "" }
            else if ch == "\n" || ch == "\r\n" || ch == "\r" { row.append(field); field = ""; rows.append(row); row = [] }
            else { field.append(ch) }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }

    private static func cleaned(_ text: String) -> String {
        let collapsed = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return collapsed.isEmpty ? "Movimiento" : String(collapsed.prefix(120))
    }

    // MARK: Values

    /// yyyy-MM-dd from ISO, yyyyMMdd, and day-first or month-first numbers. When both parts fit a month, the day comes first.
    static func parseDate(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespaces)
        let parts = text.split(whereSeparator: { "/-.T ".contains($0) }).map(String.init)
        func build(_ y: Int, _ m: Int, _ d: Int) -> String? {
            var comps = DateComponents(); comps.year = y; comps.month = m; comps.day = d
            guard (1...12).contains(m), (1...31).contains(d), y >= 1990, y <= 2100,
                  let date = Calendar(identifier: .gregorian).date(from: comps),
                  Calendar(identifier: .gregorian).dateComponents([.month, .day], from: date) == DateComponents(month: m, day: d) else { return nil }
            return String(format: "%04d-%02d-%02d", y, m, d)
        }
        if parts.count == 1, parts[0].count == 8, let n = Int(parts[0]) { return build(n / 10_000, n / 100 % 100, n % 100) }
        guard parts.count >= 3, let a = Int(parts[0]), let b = Int(parts[1]), let c = Int(parts[2]) else { return nil }
        if parts[0].count == 4 { return build(a, b, c) }
        let year = parts[2].count == 2 ? 2000 + c : c
        return b > 12 ? build(year, a, b) : build(year, b, a)
    }

    /// Cents from "1,234.56", "1.234,56", "(45.00)", "RD$ -45", "45-". Nil when no digits.
    static func parseAmount(_ raw: String) -> Int? {
        var text = raw.trimmingCharacters(in: .whitespaces)
        let negative = text.contains("-") || (text.contains("(") && text.contains(")"))
        text = text.filter { $0.isNumber || $0 == "," || $0 == "." }
        guard text.contains(where: \.isNumber) else { return nil }
        let lastComma = text.lastIndex(of: ","), lastDot = text.lastIndex(of: ".")
        var decimal: Character?
        switch (lastComma, lastDot) {
        case let (c?, d?): decimal = c > d ? "," : "."
        case let (c?, nil): decimal = separatorIsDecimal(text, ",", c) ? "," : nil
        case let (nil, d?): decimal = separatorIsDecimal(text, ".", d) ? "." : nil
        default: break
        }
        var normalized = ""
        for ch in text {
            if ch.isNumber { normalized.append(ch) } else if ch == decimal, !normalized.contains(".") { normalized.append(".") }
        }
        guard let value = Double(normalized) else { return nil }
        let cents = Cents.from(value)
        return negative ? -cents : cents
    }

    /// A lone separator is thousands only when exactly three digits follow it and it is not repeated.
    private static func separatorIsDecimal(_ text: String, _ sep: Character, _ last: String.Index) -> Bool {
        if text.filter({ $0 == sep }).count > 1 { return false }
        return text[text.index(after: last)...].count != 3
    }

    static let sample = """
    Fecha,Descripción,Débito,Crédito
    2026-12-02,SUPERMERCADO NACIONAL,2840.00,
    2026-12-03,Uber,485.00,
    2026-12-05,Nómina,,18500.00
    2026-12-07,Farmacia Carol,1260.00,
    """
}
