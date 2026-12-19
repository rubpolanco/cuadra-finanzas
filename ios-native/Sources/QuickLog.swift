import Foundation

/// Silent logging used by the Back Tap shortcut: parse, then write through the normal `Store.addTransaction` path,
/// so the entry is kept in the outbox and the local snapshot like any other.
@MainActor
enum QuickLog {
    enum Outcome: Equatable {
        case saved(merchant: String, category: String)
        case invalid
        case notReady
    }

    static func record(amount: Double, description: String, account: String?, income: Bool, in store: Store) async -> Outcome {
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard amount.isFinite, amount > 0, !text.isEmpty else { return .invalid }
        guard store.signedIn || store.isDemo else { return .notReady }
        let parsed = SmartEntry.parse(text, accounts: store.accounts, isIncome: income, history: store.transactions)
        var category = income ? "Otros ingresos" : "Otros gastos"
        // A keyword for the other direction ("cobré" on an expense) must not decide the category.
        if let found = parsed.category, parsed.isIncome ?? income == income { category = found }
        let chosen = pick(account, from: store.accounts) ?? parsed.account ?? "Efectivo"
        let ok = await store.addTransaction(merchant: text, signedAmount: income ? amount : -amount, category: category, account: chosen, currency: Money.base, date: store.todayString(), tags: [], roundUp: !income)
        if ok { store.persist() }
        return ok ? .saved(merchant: text, category: category) : .invalid
    }

    /// Accepts the account name, its institution, or the "institution · name" label.
    static func pick(_ text: String?, from accounts: [Account]) -> String? {
        guard let wanted = text?.trimmingCharacters(in: .whitespaces).lowercased(), !wanted.isEmpty else { return nil }
        let match = accounts.first { "\($0.institution) · \($0.name)".lowercased() == wanted }
            ?? accounts.first { $0.name.lowercased() == wanted || $0.institution.lowercased() == wanted }
            ?? accounts.first { $0.name.lowercased().contains(wanted) || $0.institution.lowercased().contains(wanted) }
        return match.map { "\($0.institution) · \($0.name)" } ?? (wanted == "efectivo" ? "Efectivo" : nil)
    }
}

extension Store {
    /// One store for the app and for intents that run without opening it, so both see the same data.
    static let shared = Store()
}
