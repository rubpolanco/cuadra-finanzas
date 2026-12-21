import Foundation

extension Persistence {
    /// Unusual spending choices of one user, in their own file under Application Support (file protected). Never uploaded.
    @discardableResult
    static func saveUnusual(_ state: UnusualState, uid: String) -> Bool {
        guard let url = fileURL("unusual-\(uid)") else { return false }
        if state.isEmpty { try? FileManager.default.removeItem(at: url); return true }
        do { try JSONEncoder().encode(state).write(to: url, options: [.atomic, .completeFileProtection]); return true }
        catch { Diagnostics.shared.record("persist_failed", ["file": "unusual", "error": String(describing: type(of: error))]); return false }
    }
    static func loadUnusual(uid: String) -> UnusualState? { load(UnusualState.self, name: "unusual-\(uid)") }
}

extension Store {
    func reloadUnusual() { unusual = activeUid.flatMap { Persistence.loadUnusual(uid: $0) } ?? UnusualState() }

    private func saveUnusual() {
        guard !isDemo, let uid = activeUid else { return }
        if !Persistence.saveUnusual(unusual, uid: uid) { storageFailed = true }
    }

    func updateUnusual(_ change: (inout UnusualState) -> Void) {
        change(&unusual)
        saveUnusual()
    }

    func mergeUnusual(_ incoming: UnusualState) { updateUnusual { $0.merge(incoming) } }
    func dismissUnusual(_ id: String) { updateUnusual { $0.dismiss(id) } }
    func silenceUnusual(_ kind: UnusualSpending.Kind, merchant: String) { updateUnusual { $0.silence(kind, merchant: merchant) } }

    func refreshUnusual() async {
        let found = await unusualFindings()
        if found != unusualOpen { unusualOpen = found }
    }

    /// Open findings for the current data, computed off the main thread. Missing-rate currencies are skipped.
    func unusualFindings(now: Date = Date()) async -> [UnusualSpending.Finding] {
        let list = transactions, names = recurringItems.filter(\.active).map(\.name), state = unusual
        let rates = Self.rates, base = Money.base
        return await Task.detached(priority: .userInitiated) {
            UnusualSpending.detect(transactions: list, recurringNames: names, state: state, now: now) { cents, currency in
                currency == base ? cents : rates[currency].map { Cents.convert(cents, rate: $0) }
            }
        }.value
    }
}
