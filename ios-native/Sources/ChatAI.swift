import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Chat over the user's own data. Questions the rules understand get an exact rule-based answer on any iOS.
/// The rest goes to Apple's on-device model, which only asks small read-only tools; nothing leaves the phone.
@MainActor
final class ChatModel: ObservableObject {
    struct Message: Identifiable, Equatable {
        let id = UUID()
        let fromUser: Bool
        var text: String
        /// Screen the answer can open, when the question was understood.
        var destination: AskDestination? = nil
        /// Questions to try after an answer that was not understood.
        var suggestions: [String] = []
    }

    @Published private(set) var messages: [Message] = []
    @Published private(set) var busy = false

    /// True when Apple Intelligence can run the on-device model. Questions are answered without it too.
    static var isAvailable: Bool { CoachAI.isAvailable }

    #if canImport(FoundationModels)
    /// A `LanguageModelSession`, held untyped because the class itself runs on older systems.
    private var sessionStore: Any?
    private let log = AskToolLog()
    #endif

    /// The model's wording is shown only when every figure in it came from a tool; otherwise the question counts as not understood.
    func send(_ text: String, data: @escaping @MainActor @Sendable () -> AskData) async {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !busy else { return }
        messages.append(Message(fromUser: true, text: question))
        busy = true
        defer { busy = false }
        let snapshot = data()
        let intent = AskParser.parse(question, vocabulary: AskVocabulary(snapshot), now: snapshot.now, calendar: snapshot.calendar)
        var reply = AskEngine.answer(intent, snapshot)
        if !reply.understood, let modelText = await askModel(question, data: data) {
            reply = AskAnswer(text: modelText)
        }
        messages.append(Message(fromUser: false, text: reply.text, destination: reply.destination, suggestions: reply.suggestions))
    }

    /// The model's answer, or nil when it is unavailable, fails, or states a figure no tool returned.
    private func askModel(_ question: String, data: @escaping @MainActor @Sendable () -> AskData) async -> String? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), Self.isAvailable else { return nil }
        do {
            let session = (sessionStore as? LanguageModelSession) ?? LanguageModelSession(tools: Self.tools(data: data, log: log), instructions: Self.instructions)
            sessionStore = session
            await log.clear()
            let answer = try await session.respond(to: question).content.trimmingCharacters(in: .whitespacesAndNewlines)
            let sources = await log.outputs() + [question]
            guard AskGuard.isGrounded(answer, sources: sources) else {
                Diagnostics.shared.record("ai_error", ["feature": "chat", "error": "ungrounded"])
                return nil
            }
            return answer
        } catch {
            // A long chat can overflow the model's window; start a fresh session next time.
            sessionStore = nil
            Diagnostics.shared.record("ai_error", ["feature": "chat", "error": String(describing: type(of: error))])
            return nil
        }
        #else
        return nil
        #endif
    }

    func reset() {
        messages = []
        #if canImport(FoundationModels)
        sessionStore = nil
        #endif
    }

    static let instructions = "You are the assistant inside a personal finance app. Answer only from what the tools return; call a tool for any figure. If the tools have no data, say so. Never invent numbers and never calculate new ones. Do not give investment, tax or legal advice. Keep answers to two or three short sentences, in the language of the question."
}

extension AskData {
    /// The same facts in the shape the older assistant tools read.
    var chat: ChatData {
        ChatData(transactions: transactions, accounts: accounts, budgets: budgets, recurring: recurring, debts: debts, now: now, calendar: calendar, convert: convert)
    }
}

#if canImport(FoundationModels)
/// What the tools returned during one question, so the model's wording can be checked against it.
actor AskToolLog {
    private var items: [String] = []
    func add(_ text: String) { items.append(text) }
    func clear() { items = [] }
    func outputs() -> [String] { items }
}

@available(iOS 26.0, *)
extension ChatModel {
    static func tools(data: @escaping @MainActor @Sendable () -> AskData, log: AskToolLog) -> [any Tool] {
        let chat: @MainActor @Sendable () -> ChatData = { data().chat }
        return [AnswerTool(data: data, log: log), SpendingTool(data: chat, log: log), BalancesTool(data: chat, log: log), UpcomingTool(data: chat, log: log), BudgetTool(data: chat, log: log), SearchTool(data: chat, log: log)]
    }
}

@available(iOS 26.0, *)
struct AnswerTool: Tool {
    let name = "answerQuestion"
    let description = "Exact answer to a question about spending, income, biggest category, comparison with last month, budget left, upcoming bills, subscriptions, debts, goals, net worth or safe to spend. Pass the question as the user wrote it."
    let data: @MainActor @Sendable () -> AskData
    let log: AskToolLog
    @Generable struct Arguments {
        @Guide(description: "The user's question, in their own words") var question: String
    }
    func call(arguments: Arguments) async throws -> String {
        let snapshot = await data()
        let answer = AskEngine.answer(AskParser.parse(arguments.question, vocabulary: AskVocabulary(snapshot), now: snapshot.now, calendar: snapshot.calendar), snapshot)
        let out = answer.understood ? answer.text : "No exact answer for that question."
        await log.add(out)
        return out
    }
}

@available(iOS 26.0, *)
struct SpendingTool: Tool {
    let name = "spending"
    let description = "Money spent and received in a period, optionally for one category, with the top categories."
    let data: @MainActor @Sendable () -> ChatData
    let log: AskToolLog
    @Generable struct Arguments {
        @Guide(description: "One of: week, month, lastMonth, year") var period: String
        @Guide(description: "Category name, or empty for all categories") var category: String
    }
    func call(arguments: Arguments) async throws -> String {
        let out = await data().spendingText(period: arguments.period, category: arguments.category)
        await log.add(out)
        return out
    }
}

@available(iOS 26.0, *)
struct BalancesTool: Tool {
    let name = "accountBalances"
    let description = "Current balance of every account and the total."
    let data: @MainActor @Sendable () -> ChatData
    let log: AskToolLog
    @Generable struct Arguments {
        @Guide(description: "Always empty") var unused: String
    }
    func call(arguments: Arguments) async throws -> String {
        let out = await data().balancesText()
        await log.add(out)
        return out
    }
}

@available(iOS 26.0, *)
struct UpcomingTool: Tool {
    let name = "upcomingPayments"
    let description = "Bills, subscriptions and debt payments due soon."
    let data: @MainActor @Sendable () -> ChatData
    let log: AskToolLog
    @Generable struct Arguments {
        @Guide(description: "How many days ahead to look, 1 to 60") var days: Int
    }
    func call(arguments: Arguments) async throws -> String {
        let out = await data().upcomingText(days: arguments.days)
        await log.add(out)
        return out
    }
}

@available(iOS 26.0, *)
struct BudgetTool: Tool {
    let name = "budgetStatus"
    let description = "This month's budget: planned, spent and left for each category."
    let data: @MainActor @Sendable () -> ChatData
    let log: AskToolLog
    @Generable struct Arguments {
        @Guide(description: "Always empty") var unused: String
    }
    func call(arguments: Arguments) async throws -> String {
        let out = await data().budgetText()
        await log.add(out)
        return out
    }
}

@available(iOS 26.0, *)
struct SearchTool: Tool {
    let name = "findTransactions"
    let description = "The latest transactions whose merchant contains some text."
    let data: @MainActor @Sendable () -> ChatData
    let log: AskToolLog
    @Generable struct Arguments {
        @Guide(description: "Merchant name or part of it") var query: String
    }
    func call(arguments: Arguments) async throws -> String {
        let out = await data().searchText(arguments.query)
        await log.add(out)
        return out
    }
}
#endif
