import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Chat over the user's own data with Apple's on-device model. The model never sees the data directly:
/// it asks small read-only tools, which answer from `ChatData`. Nothing leaves the phone.
@MainActor
final class ChatModel: ObservableObject {
    struct Message: Identifiable, Equatable {
        let id = UUID()
        let fromUser: Bool
        var text: String
    }

    @Published private(set) var messages: [Message] = []
    @Published private(set) var busy = false

    static var isAvailable: Bool { CoachAI.isAvailable }

    #if canImport(FoundationModels)
    private var session: LanguageModelSession?
    #endif

    func send(_ text: String, data: @escaping @MainActor @Sendable () -> ChatData) async {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !busy else { return }
        messages.append(Message(fromUser: true, text: question))
        busy = true
        defer { busy = false }
        #if canImport(FoundationModels)
        guard Self.isAvailable else { messages.append(Message(fromUser: false, text: CoachAI.unavailableMessage)); return }
        do {
            let session = session ?? LanguageModelSession(tools: [SpendingTool(data: data), BalancesTool(data: data), UpcomingTool(data: data), BudgetTool(data: data), SearchTool(data: data)], instructions: Self.instructions)
            self.session = session
            let answer = try await session.respond(to: question).content.trimmingCharacters(in: .whitespacesAndNewlines)
            messages.append(Message(fromUser: false, text: answer.isEmpty ? tr("No encontré una respuesta.") : answer))
        } catch {
            // A long chat can overflow the model's window; start a fresh session next time.
            session = nil
            Diagnostics.shared.record("ai_error", ["feature": "chat", "error": String(describing: type(of: error))])
            messages.append(Message(fromUser: false, text: tr("No pude responder. Inténtalo de nuevo.")))
        }
        #else
        messages.append(Message(fromUser: false, text: tr("Necesita Apple Intelligence.")))
        #endif
    }

    func reset() {
        messages = []
        #if canImport(FoundationModels)
        session = nil
        #endif
    }

    static let instructions = "You are the assistant inside a personal finance app. Answer only from what the tools return; call a tool for any figure. If the tools have no data, say so. Never invent numbers. Do not give investment, tax or legal advice. Keep answers to two or three short sentences, in the language of the question."
}

#if canImport(FoundationModels)
struct SpendingTool: Tool {
    let name = "spending"
    let description = "Money spent and received in a period, optionally for one category, with the top categories."
    let data: @MainActor @Sendable () -> ChatData
    @Generable struct Arguments {
        @Guide(description: "One of: week, month, lastMonth, year") var period: String
        @Guide(description: "Category name, or empty for all categories") var category: String
    }
    func call(arguments: Arguments) async throws -> String { await data().spendingText(period: arguments.period, category: arguments.category) }
}

struct BalancesTool: Tool {
    let name = "accountBalances"
    let description = "Current balance of every account and the total."
    let data: @MainActor @Sendable () -> ChatData
    @Generable struct Arguments {
        @Guide(description: "Always empty") var unused: String
    }
    func call(arguments: Arguments) async throws -> String { await data().balancesText() }
}

struct UpcomingTool: Tool {
    let name = "upcomingPayments"
    let description = "Bills, subscriptions and debt payments due soon."
    let data: @MainActor @Sendable () -> ChatData
    @Generable struct Arguments {
        @Guide(description: "How many days ahead to look, 1 to 60") var days: Int
    }
    func call(arguments: Arguments) async throws -> String { await data().upcomingText(days: arguments.days) }
}

struct BudgetTool: Tool {
    let name = "budgetStatus"
    let description = "This month's budget: planned, spent and left for each category."
    let data: @MainActor @Sendable () -> ChatData
    @Generable struct Arguments {
        @Guide(description: "Always empty") var unused: String
    }
    func call(arguments: Arguments) async throws -> String { await data().budgetText() }
}

struct SearchTool: Tool {
    let name = "findTransactions"
    let description = "The latest transactions whose merchant contains some text."
    let data: @MainActor @Sendable () -> ChatData
    @Generable struct Arguments {
        @Guide(description: "Merchant name or part of it") var query: String
    }
    func call(arguments: Arguments) async throws -> String { await data().searchText(arguments.query) }
}
#endif
