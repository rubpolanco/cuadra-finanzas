import Testing
import Foundation
@testable import Cuadra

/// The English file must cover every new string, with the same placeholders, and both languages must parse to the same question.
@Suite struct AskLocalizationTests {
    private static let english: Bundle? = Bundle.main.path(forResource: "en", ofType: "lproj").flatMap { Bundle(path: $0) }
    private static let missing = "\u{0}missing"

    private static func en(_ key: String) -> String? {
        let value = english?.localizedString(forKey: key, value: missing, table: nil)
        return value == missing ? nil : value
    }

    private static func placeholders(_ text: String) -> [String] {
        var found: [String] = []
        var rest = Substring(text)
        while let range = rest.range(of: "%(?!%)[0-9$.]*(lld|@|d|f|s)", options: .regularExpression) {
            found.append(String(rest[range]))
            rest = rest[range.upperBound...]
        }
        return found
    }

    private static let formatKeys: [String] = [
        "Últimos %lld días",
        "Sin tasa de cambio para %@: se cuentan 1 a 1.",
        "%@, %@: sin movimientos.",
        "%@: sin movimientos.",
        "%@, %@",
        "%@: gastaste %@ en %lld movimientos.",
        "%@: sin ingresos registrados.",
        "%@: ingresaste %@.",
        "%@: sin gastos registrados.",
        "%@: tu mayor categoría es %@ con %@, el %lld%% de lo que gastaste.",
        "%@: tu gasto más grande fue %@ por %@, el %@.",
        "%@%@: %@, contra %@ en %@.",
        "%@%@ y %@: sin gastos registrados.",
        "Sube %lld%%.",
        "Baja %lld%%.",
        "te quedan %@ de %@.",
        "te pasaste por %@ de %@.",
        "No hay pagos en los próximos %lld días.",
        "En los próximos %lld días: %lld pagos por %@.",
        "%@: %@, en %lld días",
        "Tus %lld suscripciones suman %@ al mes.",
        "Debes %@ en %lld deudas. Los pagos mínimos suman %@ al mes.",
        "Tienes %@ en %lld cuentas.",
        "Tu patrimonio es %@: %@ en cuentas menos %@ en deudas.",
        "Este mes ya no queda margen: libre para gastar es %@.",
        "Puedes gastar hasta %@ por día durante %lld días. Libre este mes: %@.",
        "%@: llevas %@ de %@, el %lld%%. Faltan %@.",
        "%lld metas: llevas %@ de %@, el %lld%%.",
        "%@: %lld%%, faltan %@",
        "Tu pago de %@ se reparte así: %@ reservados para pagos y deudas, %@ para sobres, %@ para metas y %@ sin asignar.",
        "Tu pago no cubre todo: faltan %@.",
        "Sin tipo de cambio, no incluidos: %@.",
    ]

    @Test(arguments: formatKeys)
    func formatStringHasEnglishWithTheSamePlaceholders(_ key: String) {
        let value = Self.en(key)
        #expect(value != nil)
        #expect(Self.placeholders(key) == Self.placeholders(value ?? ""))
    }

    @Test(arguments: AskEngine.suggestedQuestions)
    func suggestionHasEnglishAndBothLanguagesMeanTheSame(_ question: String) {
        let value = Self.en(question)
        #expect(value != nil)
        let spanish = AskParser.parse(question)
        #expect(spanish != .unknown)
        #expect(spanish == AskParser.parse(value ?? ""))
    }
}
