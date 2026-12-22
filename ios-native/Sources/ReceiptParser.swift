import Foundation
import Vision

/// Reads the merchant, total and date out of the text lines of a receipt photo.
enum ReceiptParser {
    struct Result: Equatable { var merchant: String?; var cents: Int?; var date: String? }

    static func parse(_ lines: [String]) -> Result {
        Result(merchant: merchant(lines), cents: total(lines), date: date(lines))
    }

    /// Currency is deliberately a hint. The user still confirms it in the form before saving.
    static func currency(_ lines: [String]) -> String? {
        let text = lines.joined(separator: " ").uppercased()
        if text.contains("USD") || text.contains("US$") || text.contains("DÓLAR") || text.contains("DOLAR") { return "USD" }
        if text.contains("EUR") || text.contains("€") || text.contains("EURO") { return "EUR" }
        if text.contains("DOP") || text.contains("RD$") || text.contains("PESO") { return "DOP" }
        return nil
    }

    /// Low confidence means at least one field needed manual confirmation.
    static func confidence(_ result: Result, lines: [String]) -> Int {
        var score = 0
        if result.merchant != nil { score += 35 }
        if result.cents != nil { score += 45 }
        if result.date != nil { score += 10 }
        if currency(lines) != nil { score += 10 }
        return score
    }

    private static let skipForMerchant = ["factura", "ncf", "rnc", "fecha", "tel", "hora", "caja", "cajero", "gracias", "cliente", "ticket", "recibo", "www", "http", "@", "sucursal", "direccion", "dirección"]

    /// The first line that looks like a business name: mostly letters, not a label.
    private static func merchant(_ lines: [String]) -> String? {
        for raw in lines.prefix(8) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let letters = line.filter(\.isLetter).count
            guard line.count >= 3, letters >= 3, Double(letters) / Double(line.count) >= 0.6 else { continue }
            if skipForMerchant.contains(where: { line.lowercased().contains($0) }) { continue }
            return String(line.prefix(60))
        }
        return nil
    }

    private static let totalWords = ["total", "a pagar", "importe", "monto a"]
    private static let notTotal = ["subtotal", "sub total", "sub-total", "itbis", "impuesto", "descuento", "cambio", "recibido", "propina", "tax"]

    /// The largest amount on a "total" line, or the largest amount anywhere when no line says total.
    private static func total(_ lines: [String]) -> Int? {
        // A date is not money: its year would otherwise read as 2026.00 when the total sits on its own line.
        func amounts(_ line: String, centsOnly: Bool = false) -> [Int] {
            let text = line.replacingOccurrences(of: #"\d{1,4}[/\-.]\d{1,2}[/\-.]\d{1,4}"#, with: " ", options: .regularExpression)
            return tokens(text).filter { !centsOnly || $0.range(of: #"[.,]\d{2}$"#, options: .regularExpression) != nil }.compactMap(BankImport.parseAmount).filter { $0 > 0 }
        }
        let labelled = lines.filter { line in
            let l = line.lowercased()
            return totalWords.contains { l.contains($0) } && !notTotal.contains { l.contains($0) }
        }.flatMap { amounts($0) }
        if let best = labelled.max() { return best }
        let candidates = lines.filter { l in !["cambio", "recibido", "efectivo", "rnc", "tel", "ncf"].contains { l.lowercased().contains($0) } }
        // Receipts print cents, so an amount with cents beats a bare number such as a quantity or an id.
        return candidates.flatMap { amounts($0, centsOnly: true) }.max() ?? candidates.flatMap { amounts($0) }.max()
    }

    private static func date(_ lines: [String]) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"\d{1,4}[/\-.]\d{1,2}[/\-.]\d{1,4}"#) else { return nil }
        for line in lines {
            let range = NSRange(line.startIndex..., in: line)
            for match in regex.matches(in: line, range: range) {
                if let r = Range(match.range, in: line), let iso = BankImport.parseDate(String(line[r])) { return iso }
            }
        }
        return nil
    }

    /// Number-like pieces of a line. Only tokens with cents or a thousands separator count as money when they are long, to skip phone numbers and ids.
    private static func tokens(_ line: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\d[\d.,]*\d|\d"#) else { return [] }
        let range = NSRange(line.startIndex..., in: line)
        return regex.matches(in: line, range: range).compactMap { m in
            guard let r = Range(m.range, in: line) else { return nil }
            let token = String(line[r])
            let digits = token.filter(\.isNumber).count
            return digits > 9 || (digits > 6 && !token.contains(where: { ".,".contains($0) })) ? nil : token
        }
    }
}

enum ReceiptScanner {
    /// Text lines recognised in an image, top to bottom. Runs off the main thread, nothing leaves the device.
    static func lines(from data: Data) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            var found: [String] = []
            let request = VNRecognizeTextRequest { request, _ in
                found = (request.results as? [VNRecognizedTextObservation])?.compactMap { $0.topCandidates(1).first?.string } ?? []
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["es-ES", "en-US"]
            try? VNImageRequestHandler(data: data).perform([request])
            return found
        }.value
    }
}
