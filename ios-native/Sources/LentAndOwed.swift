import Foundation

/// One loan between the user and another person. `direction` is "lent" (they owe me) or "owed" (I owe them).
struct Loan: Identifiable, Codable, Hashable {
    var id: String?
    var counterparty: String
    var direction: String
    var amountCents: Int
    var currency: String
    var date: String
    var dueOn: String?
    var note: String?
    var status: String
    enum CodingKeys: String, CodingKey { case id, counterparty, direction, amountCents = "amount_cents", currency, date = "loan_date", dueOn = "due_on", note, status }
    var isLent: Bool { direction == "lent" }
}

struct LoanRepayment: Identifiable, Codable, Hashable {
    var id: String?
    var loanId: String
    var amountCents: Int
    var date: String
    enum CodingKeys: String, CodingKey { case id, loanId = "loan_id", amountCents = "amount_cents", date = "repaid_on" }
}

/// Money lent and owed between people. On since docs/migrations/2026-12-lent-and-owed.sql was applied.
/// Set to false to stop all fetching, queuing, uploading and display.
enum LentAndOwed {
    static let enabled = true

    struct Group: Equatable {
        let person: String
        let loans: [Loan]
        /// Remaining amounts in the base currency, in cents.
        let lentCents: Int
        let owedCents: Int
    }
    struct Totals: Equatable { var lentCents = 0; var owedCents = 0 }

    static func repaidCents(_ loan: Loan, _ repayments: [LoanRepayment]) -> Int {
        guard let id = loan.id else { return 0 }
        return repayments.filter { $0.loanId == id && $0.amountCents > 0 }.reduce(0) { $0 + $1.amountCents }
    }

    /// Amount minus repayments, never negative.
    static func remainingCents(_ loan: Loan, _ repayments: [LoanRepayment]) -> Int {
        max(0, loan.amountCents - repaidCents(loan, repayments))
    }

    static func isOpen(_ loan: Loan, _ repayments: [LoanRepayment]) -> Bool {
        loan.status == "open" && remainingCents(loan, repayments) > 0
    }

    /// What to store for a repayment: a payment above the remaining amount only closes the loan.
    static func appliedCents(_ requested: Int, remaining: Int) -> Int { max(0, min(requested, remaining)) }

    /// Repayments cannot be dated before the loan was created.
    /// Dates use the canonical yyyy-MM-dd representation, so text comparison is chronological.
    static func repaymentDateIsValid(_ loan: Loan, date: String) -> Bool {
        date >= loan.date
    }

    /// Open loans grouped by person (names compare ignoring case and outer spaces), largest total first.
    static func groups(_ loans: [Loan], _ repayments: [LoanRepayment], convert: Aggregates.Convert) -> [Group] {
        var byPerson: [String: [Loan]] = [:]
        var display: [String: String] = [:]
        for loan in loans where isOpen(loan, repayments) {
            let name = loan.counterparty.trimmingCharacters(in: .whitespaces)
            let key = name.lowercased()
            byPerson[key, default: []].append(loan)
            if display[key] == nil { display[key] = name }
        }
        let groups = byPerson.map { key, list -> Group in
            var lent = 0, owed = 0
            for loan in list {
                let base = Cents.from(convert(Double(remainingCents(loan, repayments)) / 100, loan.currency))
                if loan.isLent { lent += base } else { owed += base }
            }
            return Group(person: display[key] ?? key, loans: list.sorted { $0.date != $1.date ? $0.date > $1.date : ($0.id ?? "") < ($1.id ?? "") }, lentCents: lent, owedCents: owed)
        }
        return groups.sorted { ($0.lentCents + $0.owedCents) != ($1.lentCents + $1.owedCents) ? ($0.lentCents + $0.owedCents) > ($1.lentCents + $1.owedCents) : $0.person < $1.person }
    }

    static func totals(_ groups: [Group]) -> Totals {
        Totals(lentCents: groups.reduce(0) { $0 + $1.lentCents }, owedCents: groups.reduce(0) { $0 + $1.owedCents })
    }

    enum Problem: Equatable { case noName, notPositive, badDirection, dueBeforeLoan }
    /// Nil when the loan can be saved. Dates are "yyyy-MM-dd", so they compare as text.
    static func problem(counterparty: String, direction: String, cents: Int, date: String, dueOn: String?) -> Problem? {
        if counterparty.trimmingCharacters(in: .whitespaces).isEmpty { return .noName }
        if cents <= 0 { return .notPositive }
        if direction != "lent" && direction != "owed" { return .badDirection }
        if let dueOn, !dueOn.isEmpty, dueOn < date { return .dueBeforeLoan }
        return nil
    }

    /// 9:00 on the due day, or nil when that moment has passed.
    static func reminderDate(dueOn: String?, now: Date, calendar: Calendar = .current) -> Date? {
        guard let dueOn, let day = Fmt.day.date(from: dueOn) else { return nil }
        let fire = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: calendar.startOfDay(for: day))
        return fire.flatMap { $0 > now ? $0 : nil }
    }
}
