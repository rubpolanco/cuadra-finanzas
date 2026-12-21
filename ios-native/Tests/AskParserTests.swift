import Testing
import Foundation
@testable import Cuadra

private struct ParseCase: Sendable, CustomTestStringConvertible {
    let question: String
    let intent: AskIntent
    var testDescription: String { question }
}

/// Phrasing in Spanish and English maps to one intent. Now is 2026-05-20.
@Suite(.serialized)
struct AskParserTests {
    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        return c
    }
    private static var now: Date { calendar.date(from: DateComponents(year: 2026, month: 5, day: 20, hour: 12)) ?? Date() }
    private static let vocabulary = AskVocabulary(merchants: ["Uber", "Supermercado Central", "Netflix"], goals: ["Viaje a España", "Fondo de emergencia"])
    private static func parse(_ text: String) -> AskIntent { AskParser.parse(text, vocabulary: vocabulary, now: now, calendar: calendar) }

    private static let cases: [ParseCase] = [
        ParseCase(question: "¿Cuánto gasté este mes?", intent: .spending(.thisMonth, category: nil, merchant: nil)),
        ParseCase(question: "how much did I spend this month", intent: .spending(.thisMonth, category: nil, merchant: nil)),
        ParseCase(question: "cuanto gaste", intent: .spending(.thisMonth, category: nil, merchant: nil)),
        ParseCase(question: "¿Cuánto gasté en comida?", intent: .spending(.thisMonth, category: "Alimentación", merchant: nil)),
        ParseCase(question: "¿Cuánto gasté en alimentación el mes pasado?", intent: .spending(.lastMonth, category: "Alimentación", merchant: nil)),
        ParseCase(question: "how much did I spend on groceries last month", intent: .spending(.lastMonth, category: "Supermercado", merchant: nil)),
        ParseCase(question: "gasto en gasolina esta semana", intent: .spending(.week, category: "Combustible", merchant: nil)),
        ParseCase(question: "¿Cuánto gasté en Uber?", intent: .spending(.thisMonth, category: nil, merchant: "Uber")),
        ParseCase(question: "what did I spend at netflix", intent: .spending(.thisMonth, category: nil, merchant: "Netflix")),
        ParseCase(question: "cuanto gaste en abril", intent: .spending(.lastMonth, category: nil, merchant: nil)),
        ParseCase(question: "spent in March", intent: .spending(.month(year: 2026, month: 3), category: nil, merchant: nil)),
        ParseCase(question: "gastos de noviembre de 2025", intent: .spending(.month(year: 2025, month: 11), category: nil, merchant: nil)),
        ParseCase(question: "how much did I spend in december", intent: .spending(.month(year: 2025, month: 12), category: nil, merchant: nil)),
        ParseCase(question: "gasté en mayo", intent: .spending(.thisMonth, category: nil, merchant: nil)),
        ParseCase(question: "¿Cuánto gasté hoy?", intent: .spending(.today, category: nil, merchant: nil)),
        ParseCase(question: "gastos en los últimos 30 días", intent: .spending(.days(30), category: nil, merchant: nil)),
        ParseCase(question: "spending in the last 2 weeks", intent: .spending(.days(14), category: nil, merchant: nil)),
        ParseCase(question: "how much did I spend this year", intent: .spending(.year, category: nil, merchant: nil)),
        ParseCase(question: "¿Cuál es mi mayor categoría?", intent: .biggestCategory(.thisMonth)),
        ParseCase(question: "what was my biggest category last month", intent: .biggestCategory(.lastMonth)),
        ParseCase(question: "¿En qué gasté más este mes?", intent: .biggestCategory(.thisMonth)),
        ParseCase(question: "¿Cuál fue mi mayor gasto?", intent: .largestExpense(.thisMonth)),
        ParseCase(question: "biggest expense this year", intent: .largestExpense(.year)),
        ParseCase(question: "¿Cuánto gané este mes?", intent: .income(.thisMonth)),
        ParseCase(question: "how much did I earn in April", intent: .income(.lastMonth)),
        ParseCase(question: "Compara con el mes pasado", intent: .compare(.thisMonth, category: nil, merchant: nil)),
        ParseCase(question: "compare my spending vs last month", intent: .compare(.thisMonth, category: nil, merchant: nil)),
        ParseCase(question: "¿Gasté más que el mes pasado en comida?", intent: .compare(.thisMonth, category: "Alimentación", merchant: nil)),
        ParseCase(question: "compara abril con marzo", intent: .compare(.lastMonth, category: nil, merchant: nil)),
        ParseCase(question: "¿Cuánto me queda por gastar?", intent: .budgetLeft(category: nil)),
        ParseCase(question: "how much do I have left to spend", intent: .budgetLeft(category: nil)),
        ParseCase(question: "¿Cómo va mi presupuesto?", intent: .budgetLeft(category: nil)),
        ParseCase(question: "how is my budget", intent: .budgetLeft(category: nil)),
        ParseCase(question: "¿Cuánto me queda en alimentación?", intent: .budgetLeft(category: "Alimentación")),
        ParseCase(question: "¿Cuánto puedo gastar hoy?", intent: .safeToSpend),
        ParseCase(question: "safe to spend today", intent: .safeToSpend),
        ParseCase(question: "how much can I spend today", intent: .safeToSpend),
        ParseCase(question: "¿Qué pagos vienen pronto?", intent: .upcoming(days: 7)),
        ParseCase(question: "upcoming bills", intent: .upcoming(days: 7)),
        ParseCase(question: "bills due in 14 days", intent: .upcoming(days: 14)),
        ParseCase(question: "pagos de los próximos 30 días", intent: .upcoming(days: 30)),
        ParseCase(question: "¿Cuánto pago en suscripciones?", intent: .subscriptions),
        ParseCase(question: "subscriptions total", intent: .subscriptions),
        ParseCase(question: "¿Cuánto debo?", intent: .debts),
        ParseCase(question: "how much do I owe", intent: .debts),
        ParseCase(question: "¿Cómo van mis metas?", intent: .goals(name: nil)),
        ParseCase(question: "goal progress", intent: .goals(name: nil)),
        ParseCase(question: "progreso de la meta Viaje a España", intent: .goals(name: "Viaje a España")),
        ParseCase(question: "¿Cuál es mi patrimonio?", intent: .netWorth),
        ParseCase(question: "what is my net worth", intent: .netWorth),
        ParseCase(question: "¿Cuánto tengo en mis cuentas?", intent: .balances),
        ParseCase(question: "what is my balance", intent: .balances),
    ]

    @Test(arguments: cases)
    fileprivate func understandsTheQuestion(_ item: ParseCase) {
        #expect(Self.parse(item.question) == item.intent)
    }

    private static let unknownQuestions: [String] = [
        "", "   ", "hola", "tell me a joke", "gasté ayer", "how much did I spend yesterday", "how much did I spend last week",
        "gasté en los últimos 3 meses", "spent in 2024", "compara abril con enero", "gastos del trimestre", "should I buy a house",
    ]

    @Test(arguments: unknownQuestions)
    func unsupportedOrUnrelatedQuestionsAreUnknown(_ question: String) {
        #expect(Self.parse(question) == .unknown)
    }

    @Test func accentsAndCaseDoNotMatter() {
        #expect(Self.parse("CUÁNTO GASTÉ EN ALIMENTACIÓN") == Self.parse("cuanto gaste en alimentacion"))
    }

    @Test func aMerchantNameIsOnlyUsedWhenItIsInTheData() {
        #expect(Self.parse("¿Cuánto gasté en Spotify?") == .unknown)
    }

    @Test func veryLongInputIsRefused() {
        #expect(Self.parse(String(repeating: "gaste ", count: 100)) == .unknown)
    }

    @Test func vocabularyComesFromTheData() {
        var data = AskData()
        data.transactions = [Tx(id: "1", merchant: "Bravo", category: "Compras", accountName: "x", amountCents: -100, currency: "DOP", occurredOn: "2026-05-01", reviewed: true, tags: nil)]
        data.goals = [Goal(id: "g", name: "Moto", targetCents: 1, currentCents: 0, currency: "DOP", deadline: nil)]
        let vocabulary = AskVocabulary(data)
        #expect(vocabulary.merchants == ["Bravo"])
        #expect(vocabulary.goals == ["Moto"])
    }

    @Test func parsedQuestionsFeedTheEngineEndToEnd() {
        var data = AskData()
        data.now = Self.now
        data.calendar = Self.calendar
        data.transactions = [Tx(id: "1", merchant: "Uber", category: "Transporte", accountName: "x", amountCents: -12_500, currency: "DOP", occurredOn: "2026-05-03", reviewed: true, tags: nil)]
        let intent = AskParser.parse("how much did I spend on Uber this month", vocabulary: AskVocabulary(data), now: data.now, calendar: data.calendar)
        let answer = AskEngine.answer(intent, data)
        #expect(answer.figures == [12_500])
        #expect(answer.destination == .transactions)
    }

    @Test func hugeWeekCountDoesNotOverflow() {
        #expect(Self.parse("bills due in 9223372036854775807 weeks") == .upcoming(days: 60))
        #expect(Self.parse("pagos próximos en 9223372036854775807 semanas") == .upcoming(days: 60))
    }
}
