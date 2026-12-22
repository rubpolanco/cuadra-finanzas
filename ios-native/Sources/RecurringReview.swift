import Foundation

enum RecurringReview {
    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let detail: String
        let icon: String
    }

    static func make(transactions: [Tx], recurring: [RecurringItem], detected: [SubscriptionDetector.Subscription], now: Date = Date(), calendar: Calendar = .current) -> [Item] {
        var out: [Item] = []
        let known = Set(recurring.map { $0.name.lowercased() })
        for item in detected where !known.contains(item.merchant.lowercased()) {
            out.append(Item(id: "new-\(item.id)", title: item.merchant, detail: "Nuevo cobro recurrente detectado", icon: "sparkles"))
        }
        for item in detected where item.priceWentUp {
            out.append(Item(id: "price-\(item.id)", title: item.merchant, detail: "El precio subió desde el último cobro", icon: "arrow.up.right"))
        }
        let soon = calendar.date(byAdding: .day, value: 7, to: now) ?? now
        for item in detected where item.nextDate <= soon {
            out.append(Item(id: "renewal-\(item.id)", title: item.merchant, detail: "Renovación próxima", icon: "calendar.badge.clock"))
        }
        for item in recurring where item.active && item.type == "income" {
            guard let expected = Fmt.day.date(from: item.nextOn), expected < now else { continue }
            let found = transactions.contains { tx in
                tx.amountCents > 0 && tx.merchant.localizedCaseInsensitiveContains(item.name) && abs(calendar.dateComponents([.day], from: expected, to: Fmt.day.date(from: tx.occurredOn) ?? expected).day ?? 99) <= 3
            }
            if !found { out.append(Item(id: "missed-\(item.id ?? item.name)", title: item.name, detail: "Ingreso recurrente no encontrado", icon: "exclamationmark.triangle.fill")) }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.id).inserted }
    }
}
