import Foundation
import SwiftUI
import UIKit

extension Store {
    /// Screenshot workflow only, demo sessions: -cuadra.sharedDemo 1 and -cuadra.forceLoans 1 fill the screens that demo data leaves empty.
    /// Nothing is saved or uploaded.
    func seedForShots() {
        let defaults = UserDefaults.standard
        guard isDemo else { return }
        if defaults.bool(forKey: "cuadra.sharedDemo") { seedShared() }
        if defaults.bool(forKey: "cuadra.forceLoans") { seedLoans() }
        seedNewScreens()
    }

    /// A two-person space where the user owes the other member, with one recorded payment.
    private func seedShared() {
        guard households.isEmpty else { return }
        let me = client.userId ?? "", other = "demo-member"
        households = [Household(id: "demo-h", name: "Casa", ownerId: me, inviteCode: "CASA-4821")]
        activeHouseholdId = "demo-h"
        householdMembers = [HouseholdMember(userId: me, role: "owner"), HouseholdMember(userId: other, role: "member")]
        let day = Fmt.day.string(from: Date())
        sharedExpenses = [
            SharedExpense(id: "demo-s1", householdId: "demo-h", merchant: "Supermercado", category: "Alimentación", amountCents: 450_000, date: day, paidBy: other),
            SharedExpense(id: "demo-s2", householdId: "demo-h", merchant: "Internet", category: "Hogar y servicios", amountCents: 250_000, date: day, paidBy: other),
            SharedExpense(id: "demo-s3", householdId: "demo-h", merchant: "Agua", category: "Hogar y servicios", amountCents: 80_000, date: day, paidBy: me),
        ]
        settlements = [Settlement(id: "demo-p1", householdId: "demo-h", from: me, to: other, amountCents: 100_000, date: day)]
    }
    private func seedLoans() {
        guard loans.isEmpty else { return }
        let day = Fmt.day.string(from: Date())
        let soon = Fmt.day.string(from: Calendar.current.date(byAdding: .day, value: 6, to: Date()) ?? Date())
        loans = [
            Loan(id: "demo-l1", counterparty: "Marcos", direction: "lent", amountCents: 1_500_000, currency: Money.base, date: day, dueOn: soon, note: "Para el alquiler", status: "open"),
            Loan(id: "demo-l2", counterparty: "Marcos", direction: "lent", amountCents: 300_000, currency: Money.base, date: day, dueOn: nil, note: nil, status: "open"),
            Loan(id: "demo-l3", counterparty: "Lucía", direction: "owed", amountCents: 800_000, currency: Money.base, date: day, dueOn: nil, note: "Cena", status: "open"),
        ]
        loanRepayments = [LoanRepayment(id: "demo-r1", loanId: "demo-l1", amountCents: 500_000, date: day)]
    }
}

/// Screenshot workflow only: reads launch arguments. Every hook is off unless its argument is passed.
enum ShotArgs {
    static func flag(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }
    static func string(_ key: String) -> String? { UserDefaults.standard.string(forKey: key) }
    /// -cuadra.seed wealth,scopes,rules,budgets
    static func seeds(_ name: String) -> Bool { (string("cuadra.seed") ?? "").split(separator: ",").contains { $0 == name } }
}

extension Store {
    /// Synthetic data for the newer screens, in memory only. Demo sessions with -cuadra.seed.
    func seedNewScreens() {
        let cal = Calendar.current, now = Date()
        func daysFromNow(_ n: Int) -> String { Fmt.day.string(from: cal.date(byAdding: .day, value: n, to: now) ?? now) }
        func monthsAgo(_ n: Int) -> Date { cal.date(byAdding: .month, value: -n, to: now) ?? now }
        func monthEnd(_ n: Int) -> String {
            let end = cal.dateInterval(of: .month, for: monthsAgo(n))?.end ?? now
            return Fmt.day.string(from: cal.date(byAdding: .day, value: -1, to: end) ?? end)
        }
        if ShotArgs.seeds("wealth") {
            let assets = [
                Asset(id: "demo-w1", name: "Apartamento", kind: .property, currency: Money.base),
                Asset(id: "demo-w2", name: "Fondo de inversión", kind: .investment, currency: Money.base, costBasisCents: 36_000_000),
                Asset(id: "demo-w3", name: "Vehículo", kind: .vehicle, currency: Money.base),
                Asset(id: "demo-w4", name: "Efectivo en casa", kind: .cash, currency: Money.base),
            ]
            var values: [Valuation] = []
            func value(_ asset: String, _ monthsBack: Int, _ cents: Int) {
                values.append(Valuation(id: "demo-v\(values.count)", assetId: asset, date: monthsBack == 0 ? Fmt.day.string(from: now) : monthEnd(monthsBack), valueCents: cents))
            }
            for back in 0...7 {
                value("demo-w1", back, 380_000_000)
                value("demo-w2", back, 38_000_000 + (7 - back) * 1_100_000)
                value("demo-w3", back, 98_000_000 - (7 - back) * 700_000)
                value("demo-w4", back, 3_500_000)
            }
            let months = (1...6).reversed().map { back -> NetWorthPoint in
                let assetsTotal = 380_000_000 + (38_000_000 + (7 - back) * 1_100_000) + (98_000_000 - (7 - back) * 700_000) + 3_500_000
                return NetWorthPoint(date: monthEnd(back), accountsNetCents: 21_000_000 + (7 - back) * 450_000, assetsCents: assetsTotal)
            }
            wealth = NetWorthBook(assets: assets, valuations: values, months: Array(months), latest: nil)
        }
        if ShotArgs.seeds("scopes") {
            scopes.accounts = ["demo-a2": .shared]
            scopes.transactions = ["demo-1": .shared, "demo-2": .shared, "demo-4": .partner, "demo-6": .shared]
        }
        if ShotArgs.seeds("rules") {
            rules = [
                TxRule(id: "demo-r1", merchantContains: "Supermercado", category: "Alimentación", accountName: nil, tags: nil, priority: 1),
                TxRule(id: "demo-r2", merchantContains: "Central", category: "Hogar y servicios", accountName: nil, tags: nil, priority: 2),
                TxRule(id: "demo-r3", merchantContains: "Netflix", category: "Vida y ocio", accountName: nil, tags: nil, appliesTo: "expense", priority: 3),
                TxRule(id: "demo-r4", merchantContains: "Spotify", category: "Vida y ocio", accountName: nil, tags: nil, matchKind: "startsWith", minCents: 10_000, maxCents: 50_000, priority: 4),
                TxRule(id: "demo-r5", merchantContains: "Tienda", category: "Hogar y servicios", accountName: nil, tags: nil, priority: 5),
            ]
        }
        if ShotArgs.seeds("budgets"), let id = activeHouseholdId {
            let month = Fmt.month.string(from: now) + "-01"
            householdBudgets = [
                HouseholdBudgets.Row(id: "demo-b1", householdId: id, category: "Alimentación", month: month, plannedCents: 1_200_000, updatedBy: nil),
                HouseholdBudgets.Row(id: "demo-b2", householdId: id, category: "Hogar y servicios", month: month, plannedCents: 300_000, updatedBy: nil),
                HouseholdBudgets.Row(id: "demo-b3", householdId: id, category: "Vida y ocio", month: month, plannedCents: 500_000, updatedBy: nil),
            ]
        }
        if ShotArgs.seeds("unusual"), !transactions.contains(where: { $0.id?.hasPrefix("shot-u") == true }) {
            let account = accounts.first?.name ?? "Cuenta Demo"
            for n in 1...4 {
                transactions.append(Tx(id: "shot-u-market-\(n)", merchant: "Mercado Jardín", category: "Alimentación", accountName: account, amountCents: -110_000, currency: Money.base, occurredOn: daysFromNow(-n * 24), reviewed: true, tags: nil))
            }
            transactions.append(Tx(id: "shot-u-market-now", merchant: "Mercado Jardín", category: "Alimentación", accountName: account, amountCents: -650_000, currency: Money.base, occurredOn: daysFromNow(0), reviewed: false, tags: nil))
            for n in 1...8 {
                transactions.append(Tx(id: "shot-u-health-\(n)", merchant: "Salud Demo \(n)", category: "Salud", accountName: account, amountCents: -52_000, currency: Money.base, occurredOn: daysFromNow(-n * 18), reviewed: true, tags: nil))
            }
            transactions.append(Tx(id: "shot-u-health-now", merchant: "Clínica Central", category: "Salud", accountName: account, amountCents: -420_000, currency: Money.base, occurredOn: daysFromNow(-1), reviewed: false, tags: nil))
            transactions.append(Tx(id: "shot-u-copy-1", merchant: "Cafetería Norte", category: "Vida y ocio", accountName: account, amountCents: -175_000, currency: Money.base, occurredOn: daysFromNow(-1), reviewed: true, tags: nil))
            transactions.append(Tx(id: "shot-u-copy-2", merchant: "Cafetería Norte", category: "Vida y ocio", accountName: account, amountCents: -175_000, currency: Money.base, occurredOn: daysFromNow(0), reviewed: false, tags: nil))
        }
        if ShotArgs.seeds("paycheck") {
            if !recurringItems.contains(where: { $0.id == "shot-pay-income" }) {
                recurringItems.append(RecurringItem(id: "shot-pay-income", name: "Pago mensual", amountCents: 18_500_000, currency: Money.base, category: "Ingresos", accountId: accounts.first?.id, type: "income", frequency: "monthly", nextOn: daysFromNow(2), active: true))
            }
            if !goals.contains(where: { $0.id == "shot-pay-goal" }) {
                goals.append(Goal(id: "shot-pay-goal", name: "Reserva de viaje", targetCents: 12_000_000, currentCents: 4_200_000, currency: Money.base, deadline: daysFromNow(120)))
            }
        }
        if ShotArgs.seeds("paycheck-confirmed") {
            let payDay = daysFromNow(0), nextPayDay = daysFromNow(14)
            paycheck.confirmed[payDay] = PaycheckSettings.Confirmed(payDate: payDay, nextPayDate: nextPayDay, paycheckCents: 18_500_000, confirmedAt: ISO8601DateFormatter().string(from: now), month: Fmt.month.string(from: now), envelopeCents: ["Alimentación": 180_000], reservedCents: 420_000)
        }
    }
}

/// Synthetic receipt pictures, drawn here. No photo of a real receipt is ever used.
enum ShotImages {
    static func receipt(_ variant: Int) -> Data {
        let names = ["Colmado Demo", "Farmacia Demo", "Cafetería Demo"]
        let name = names[variant % names.count]
        let size = CGSize(width: 800, height: 1200)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor(white: 0.82, alpha: 1).setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill(); ctx.fill(CGRect(x: 90, y: 40, width: 620, height: 1120))
            let mono = UIFont.monospacedSystemFont(ofSize: 34, weight: .regular), bold = UIFont.monospacedSystemFont(ofSize: 44, weight: .bold)
            func line(_ text: String, _ y: CGFloat, _ font: UIFont) { (text as NSString).draw(at: CGPoint(x: 130, y: y), withAttributes: [.font: font, .foregroundColor: UIColor.black]) }
            line(name.uppercased(), 90, bold)
            line("RNC 000-00000-0", 160, mono)
            line("--------------------------", 230, mono)
            let items = [("Pan", 85 + variant * 10), ("Leche", 120), ("Huevos", 210), ("Café", 340 + variant * 25), ("Jabón", 95)]
            var y: CGFloat = 290, total = 0
            for (item, price) in items { line(item.padding(toLength: 16, withPad: " ", startingAt: 0) + String(format: "%7.2f", Double(price)), y, mono); y += 60; total += price }
            line("--------------------------", y + 10, mono)
            line("TOTAL".padding(toLength: 12, withPad: " ", startingAt: 0) + String(format: "%7.2f", Double(total)), y + 80, mono)
            line("GRACIAS POR SU COMPRA", y + 200, mono)
        }
        return image.jpegData(compressionQuality: 0.8) ?? Data()
    }
}

/// Seeds three synthetic receipts under a temporary folder (local mode, nothing else touched), then shows the receipt viewer or the storage screen.
struct ShotReceipts: View {
    let viewer: Bool
    @EnvironmentObject var store: Store
    @State private var first: ReceiptRef?
    @State private var ready = false
    private let tx = Tx(id: "shot-0", merchant: "Colmado Demo", category: "Alimentación", accountName: "Nómina", amountCents: -85_000, currency: Money.base, occurredOn: Fmt.day.string(from: Date()), reviewed: true, tags: nil)

    var body: some View {
        Group {
            if !ready { Color.clear }
            else if viewer { if let first { ReceiptViewer(ref: first, tx: tx) } else { Color.black } }
            else { NavigationStack { ReceiptsStorageView() } }
        }
        .task {
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("cuadra-shots", isDirectory: true)
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            store.receiptsBase = base
            store.reloadReceipts()
            for variant in 0..<3 {
                switch store.attachReceipt(ShotImages.receipt(variant), ocrLines: ["demo"], txId: "shot-\(variant)") {
                case .saved(let ref), .duplicate(let ref): if first == nil { first = ref }
                case .failed: break
                }
            }
            ready = true
        }
    }
}
