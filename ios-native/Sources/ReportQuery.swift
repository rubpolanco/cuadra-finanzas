import Foundation

/// Whole-day arithmetic on "yyyy-MM-dd" strings. Proleptic Gregorian and independent of the phone's calendar and time zone,
/// so a report over a leap year or a year boundary does not depend on Calendar settings.
enum DayMath {
    static func isLeap(_ year: Int) -> Bool { (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 }
    static func daysIn(_ year: Int, _ month: Int) -> Int { month == 2 ? (isLeap(year) ? 29 : 28) : [4, 6, 9, 11].contains(month) ? 30 : 31 }

    /// The first 10 characters read as a real calendar day; nil for anything else.
    static func parse(_ text: String) -> (year: Int, month: Int, day: Int)? {
        let u = Array(text.utf8.prefix(10))
        guard u.count == 10, u[4] == 45, u[7] == 45 else { return nil }
        func num(_ range: Range<Int>) -> Int? {
            var value = 0
            for i in range { guard u[i] >= 48, u[i] <= 57 else { return nil }; value = value * 10 + Int(u[i] - 48) }
            return value
        }
        guard let y = num(0..<4), let m = num(5..<7), let d = num(8..<10), (1...12).contains(m), d >= 1, d <= daysIn(y, m) else { return nil }
        return (y, m, d)
    }

    static func string(_ year: Int, _ month: Int, _ day: Int) -> String {
        func pad(_ n: Int, _ width: Int) -> String { let s = String(n); return String(repeating: "0", count: max(width - s.count, 0)) + s }
        return "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2))"
    }

    /// Days since 1970-01-01.
    static func ordinal(_ y: Int, _ m: Int, _ d: Int) -> Int {
        let year = m <= 2 ? y - 1 : y
        let era = (year >= 0 ? year : year - 399) / 400
        let yoe = year - era * 400
        let doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    static func string(ordinal z0: Int) -> String {
        let z = z0 + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return string(yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    /// The Monday of the week that holds `text`; nil for an invalid day.
    static func weekStart(_ text: String) -> String? {
        guard let p = parse(text) else { return nil }
        let z = ordinal(p.year, p.month, p.day)
        return string(ordinal: z - (((z + 3) % 7) + 7) % 7)
    }
}

enum ReportRange: String, Codable, CaseIterable, Identifiable {
    case thisMonth, lastMonth, last3Months, last6Months, thisYear, lastYear, custom
    var id: Self { self }
    var label: String {
        switch self {
        case .thisMonth: "Este mes"
        case .lastMonth: "Mes pasado"
        case .last3Months: "Últimos 3 meses"
        case .last6Months: "Últimos 6 meses"
        case .thisYear: "Este año"
        case .lastYear: "Año pasado"
        case .custom: "Personalizado"
        }
    }

    /// Inclusive first and last day. The last 3 and 6 months count the current month as the newest one.
    /// A custom range with a bad date falls back to this month, and one given backwards is put in order.
    func bounds(today: Date, customFrom: String = "", customTo: String = "") -> (from: String, to: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = calendar.dateComponents([.year, .month], from: today)
        let y = now.year ?? 1970, m = now.month ?? 1
        func shifted(_ delta: Int) -> (year: Int, month: Int) { let index = y * 12 + (m - 1) + delta; return (index / 12, index % 12 + 1) }
        func first(_ delta: Int) -> String { let s = shifted(delta); return DayMath.string(s.year, s.month, 1) }
        func last(_ delta: Int) -> String { let s = shifted(delta); return DayMath.string(s.year, s.month, DayMath.daysIn(s.year, s.month)) }
        switch self {
        case .thisMonth: return (first(0), last(0))
        case .lastMonth: return (first(-1), last(-1))
        case .last3Months: return (first(-2), last(0))
        case .last6Months: return (first(-5), last(0))
        case .thisYear: return (DayMath.string(y, 1, 1), DayMath.string(y, 12, 31))
        case .lastYear: return (DayMath.string(y - 1, 1, 1), DayMath.string(y - 1, 12, 31))
        case .custom:
            guard DayMath.parse(customFrom) != nil, DayMath.parse(customTo) != nil else { return ReportRange.thisMonth.bounds(today: today) }
            let a = String(customFrom.prefix(10)), b = String(customTo.prefix(10))
            return a <= b ? (a, b) : (b, a)
        }
    }
}

enum ReportKind: String, Codable, CaseIterable, Identifiable {
    case expense, income, both
    var id: Self { self }
    var label: String { switch self { case .expense: "Gastos"; case .income: "Ingresos"; case .both: "Ambos" } }
}

enum ReportGroup: String, Codable, CaseIterable, Identifiable {
    case category, merchant, account, month, week
    var id: Self { self }
    var label: String { switch self { case .category: "Categoría"; case .merchant: "Comercio"; case .account: "Cuenta"; case .month: "Mes"; case .week: "Semana" } }
    /// Months and weeks read left to right in time, so they chart as a line.
    var isTime: Bool { self == .month || self == .week }
}

enum ReportSort: String, Codable, CaseIterable, Identifiable {
    case largest, smallest, name
    var id: Self { self }
    var label: String { switch self { case .largest: "Mayor primero"; case .smallest: "Menor primero"; case .name: "Nombre o fecha" } }
}

/// What a report asks for. Account and category filters hold names; empty means all.
struct ReportQuery: Codable, Equatable {
    var range: ReportRange = .thisMonth
    var customFrom = ""
    var customTo = ""
    var groupBy: ReportGroup = .category
    var kind: ReportKind = .expense
    var accounts: Set<String> = []
    var categories: Set<String> = []
    var includeTransfers = false
    var sort: ReportSort = .largest

    func bounds(today: Date = Date()) -> (from: String, to: String) { range.bounds(today: today, customFrom: customFrom, customTo: customTo) }

    /// A custom range needs both days. The pickers show a day even when none is stored, so fill any missing one from this month,
    /// or the report would quietly show this month while the pickers show something else.
    mutating func seedCustomDays(today: Date = Date()) {
        guard range == .custom else { return }
        let month = ReportRange.thisMonth.bounds(today: today)
        if DayMath.parse(customFrom) == nil { customFrom = month.from }
        if DayMath.parse(customTo) == nil { customTo = month.to }
    }
}

/// A report saved on the device.
struct SavedReport: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var query: ReportQuery
}
