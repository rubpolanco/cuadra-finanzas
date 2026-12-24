import Foundation

enum NetWorthExplanation {
    struct Reason: Identifiable, Equatable {
        let id: String
        let title: String
        let cents: Int
    }

    /// Decomposes the recorded monthly change into known ledger drivers and an exact remainder.
    static func make(month: String, deltaCents: Int, transactions: [Tx], payments: [DebtPayment], assets: [Asset], valuations: [Valuation], convert: (Int, String) -> Int) -> [Reason] {
        var reasons: [Reason] = []
        let income = transactions.filter { $0.occurredOn.hasPrefix(month) && $0.amountCents > 0 }.reduce(0) { $0 + convert($1.amountCents, $1.currency) }
        if income != 0 { reasons.append(Reason(id: "income", title: "Ingresos registrados", cents: income)) }
        let spending = transactions.filter { $0.occurredOn.hasPrefix(month) && $0.amountCents < 0 }.reduce(0) { $0 - convert(abs($1.amountCents), $1.currency) }
        if spending != 0 { reasons.append(Reason(id: "spending", title: "Gastos registrados", cents: spending)) }
        let debt = payments.filter { $0.paidOn.hasPrefix(month) }.reduce(0) { $0 + $1.amountCents }
        if debt != 0 { reasons.append(Reason(id: "debt", title: "Pagos de deudas", cents: debt)) }
        var assetDelta = 0
        for asset in assets {
            let values = valuations.filter { $0.assetId == asset.id && $0.date.hasPrefix(month) }.sorted { $0.date < $1.date }
            for value in values {
                let prior = valuations.filter { $0.assetId == asset.id && $0.date < value.date }.max { $0.date < $1.date }?.valueCents ?? 0
                assetDelta += convert(value.valueCents - prior, asset.currency)
            }
        }
        if assetDelta != 0 { reasons.append(Reason(id: "assets", title: "Activos y ajustes manuales", cents: assetDelta)) }
        let known = reasons.reduce(0) { $0 + $1.cents }
        let remainder = deltaCents - known
        if remainder != 0 { reasons.append(Reason(id: "remainder", title: "Saldos de cuentas y moneda", cents: remainder)) }
        return reasons
    }
}
