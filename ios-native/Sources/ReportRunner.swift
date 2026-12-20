import Foundation

/// A move between two of the user's own accounts, with the account names already looked up.
struct ReportTransfer: Equatable {
    var date: String
    var cents: Int
    var currency: String
    var from: String
    var to: String
}

struct ReportRow: Equatable, Identifiable {
    let key: String
    var incomeCents = 0
    var expenseCents = 0
    var count = 0
    var id: String { key }
    /// What the row shows for the report kind: spending, income, or what was left (income minus spending).
    func value(_ kind: ReportKind) -> Int { switch kind { case .expense: expenseCents; case .income: incomeCents; case .both: incomeCents - expenseCents } }
}

struct ReportResult: Equatable {
    var query = ReportQuery()
    var from = ""
    var to = ""
    var rows: [ReportRow] = []
    var incomeCents = 0
    var expenseCents = 0
    var transactionCount = 0
    /// Moves between own accounts in the range; shown on their own line and never part of income or spending.
    var transferCents = 0
    var transferCount = 0
    /// Currencies with no rate. Their amounts are left out of every figure here, and the screen says so.
    var missingCurrencies: [String] = []
    var excludedCount = 0
    var netCents: Int { incomeCents - expenseCents }
    var totalCents: Int { switch query.kind { case .expense: expenseCents; case .income: incomeCents; case .both: netCents } }
    var isEmpty: Bool { transactionCount == 0 && transferCount == 0 }
}

/// Runs a query over plain transactions in one pass. Positive amounts are income and negative ones spending, as in `Aggregates`,
/// so a refund counts as income here too. Split transactions count each part in its own category.
enum ReportRunner {
    /// Cents in `currency` to the base currency, or nil when there is no rate for it.
    static func converter(base: String, rates: [String: Double]) -> (Int, String) -> Int? {
        { cents, currency in
            if currency == base { return cents }
            guard let rate = rates[currency], rate > 0 else { return nil }
            return Cents.convert(cents, rate: rate)
        }
    }

    static func run(_ query: ReportQuery, today: Date = Date(), transactions: [Tx], transfers: [ReportTransfer] = [], convert: (Int, String) -> Int?) -> ReportResult {
        let (from, to) = query.bounds(today: today)
        var result = ReportResult(query: query, from: from, to: to)
        var groups: [String: ReportRow] = [:]
        var missing = Set<String>()
        let byCategory = query.groupBy == .category
        let filtersCategory = !query.categories.isEmpty

        for tx in transactions {
            let day = String(tx.occurredOn.prefix(10))
            guard day >= from, day <= to, DayMath.parse(day) != nil else { continue }
            let isIncome = tx.amountCents >= 0
            if (query.kind == .expense && isIncome) || (query.kind == .income && !isIncome) { continue }
            if !query.accounts.isEmpty, !query.accounts.contains(tx.accountName) { continue }
            let hasSplits = tx.splits?.isEmpty == false
            let parts = hasSplits && (byCategory || filtersCategory) ? TxParts.parts(tx) : [(category: tx.category, cents: abs(tx.amountCents))]
            var counted = false
            for part in parts {
                if filtersCategory, !query.categories.contains(part.category) { continue }
                guard let cents = convert(part.cents, tx.currency) else {
                    if !counted { missing.insert(tx.currency); result.excludedCount += 1; counted = true }
                    continue
                }
                let key: String
                switch query.groupBy {
                case .category: key = part.category
                case .merchant: key = tx.merchant.trimmingCharacters(in: .whitespaces)
                case .account: key = tx.accountName
                case .month: key = String(day.prefix(7))
                case .week: key = DayMath.weekStart(day) ?? day
                }
                var row = groups[key] ?? ReportRow(key: key)
                if isIncome { row.incomeCents += cents; result.incomeCents += cents } else { row.expenseCents += cents; result.expenseCents += cents }
                // A transaction is one entry in a row, however many of its parts land there.
                if byCategory || !counted { row.count += 1 }
                if !counted { result.transactionCount += 1; counted = true }
                groups[key] = row
            }
        }

        if query.includeTransfers, !filtersCategory {
            for transfer in transfers {
                let day = String(transfer.date.prefix(10))
                guard day >= from, day <= to, DayMath.parse(day) != nil else { continue }
                if !query.accounts.isEmpty, !query.accounts.contains(transfer.from), !query.accounts.contains(transfer.to) { continue }
                guard let cents = convert(abs(transfer.cents), transfer.currency) else { missing.insert(transfer.currency); result.excludedCount += 1; continue }
                result.transferCents += cents
                result.transferCount += 1
            }
        }

        let kind = query.kind
        switch query.sort {
        case .largest: result.rows = groups.values.sorted { let a = $0.value(kind), b = $1.value(kind); return a != b ? a > b : $0.key < $1.key }
        case .smallest: result.rows = groups.values.sorted { let a = $0.value(kind), b = $1.value(kind); return a != b ? a < b : $0.key < $1.key }
        case .name: result.rows = groups.values.sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
        }
        result.missingCurrencies = missing.sorted()
        return result
    }
}
