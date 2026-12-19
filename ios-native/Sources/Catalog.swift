import SwiftUI

/// One place for every category and tag suggestion the app offers.
/// Category names are stored on transactions as plain text, so existing names must never be renamed or removed.
struct CategoryInfo: Identifiable, Hashable {
    let name: String
    let icon: String
    let hex: UInt32
    /// Budget line this category counts toward. nil means it is not part of any budget line.
    let budgetGroup: String?
    var id: String { name }
}

enum Catalog {
    private static func c(_ name: String, _ icon: String, _ hex: UInt32, _ group: String? = nil) -> CategoryInfo {
        CategoryInfo(name: name, icon: icon, hex: hex, budgetGroup: group)
    }

    /// Expense categories, in sections. The first name of each section is the original category.
    static let expenseSections: [(title: String, items: [CategoryInfo])] = [
        ("Vivienda", [c("Vivienda", "house.fill", 0x4F9CE9, "Vivienda"), c("Alquiler", "key.fill", 0x4F9CE9, "Vivienda"), c("Hipoteca", "building.columns.fill", 0x4F9CE9, "Vivienda"), c("Reparaciones", "wrench.and.screwdriver.fill", 0x4F9CE9, "Vivienda")]),
        ("Comida", [c("Alimentación", "fork.knife", 0xF07C1E, "Alimentación"), c("Supermercado", "cart.fill", 0xF07C1E, "Alimentación"), c("Restaurantes", "takeoutbag.and.cup.and.straw.fill", 0xF07C1E, "Alimentación"), c("Café y snacks", "cup.and.saucer.fill", 0xF07C1E, "Alimentación")]),
        ("Transporte", [c("Transporte", "car.fill", 0x2F9E6E, "Transporte"), c("Combustible", "fuelpump.fill", 0x2F9E6E, "Transporte"), c("Transporte público", "bus.fill", 0x2F9E6E, "Transporte"), c("Mantenimiento del vehículo", "gearshape.fill", 0x2F9E6E, "Transporte"), c("Estacionamiento y peajes", "parkingsign.circle.fill", 0x2F9E6E, "Transporte")]),
        ("Hogar y servicios", [c("Hogar", "bolt.fill", 0x8B6FD8, "Hogar y servicios"), c("Servicios", "bolt.fill", 0x94A3B8, "Hogar y servicios"), c("Electricidad", "lightbulb.fill", 0x8B6FD8, "Hogar y servicios"), c("Agua", "drop.fill", 0x8B6FD8, "Hogar y servicios"), c("Internet y teléfono", "wifi", 0x8B6FD8, "Hogar y servicios"), c("Gas", "flame.fill", 0x8B6FD8, "Hogar y servicios")]),
        ("Salud", [c("Salud", "cross.case.fill", 0xE05260, "Salud"), c("Farmacia", "pills.fill", 0xE05260, "Salud"), c("Seguro médico", "heart.text.square.fill", 0xE05260, "Salud"), c("Gimnasio y bienestar", "figure.run", 0xE05260, "Salud")]),
        ("Vida y ocio", [c("Entretenimiento", "sparkles", 0x12A5A5, "Vida y ocio"), c("Suscripciones", "play.rectangle.fill", 0x12A5A5, "Vida y ocio"), c("Viajes", "airplane", 0x12A5A5, "Vida y ocio"), c("Salidas", "party.popper.fill", 0x12A5A5, "Vida y ocio")]),
        ("Educación", [c("Educación", "book.fill", 0xD9A404, "Educación"), c("Cursos y libros", "graduationcap.fill", 0xD9A404, "Educación")]),
        ("Compras", [c("Compras", "bag.fill", 0xE06BA8), c("Ropa y calzado", "tshirt.fill", 0xE06BA8), c("Electrónica", "laptopcomputer", 0xE06BA8), c("Regalos y donaciones", "gift.fill", 0xE06BA8)]),
        ("Personal y familia", [c("Cuidado personal", "scissors", 0xB06AD8), c("Hijos y familia", "person.2.fill", 0xB06AD8), c("Mascotas", "pawprint.fill", 0xB06AD8)]),
        ("Finanzas", [c("Seguros", "shield.fill", 0x5B7DB1), c("Impuestos", "doc.text.fill", 0x5B7DB1), c("Comisiones bancarias", "percent", 0x5B7DB1), c("Pago de deuda", "creditcard.fill", 0x5B7DB1), c("Ahorro e inversión", "chart.line.uptrend.xyaxis", 0x5B7DB1)]),
        ("Otros", [c("Otros gastos", "ellipsis.circle.fill", 0x94A3B8)]),
    ]

    static let incomeSections: [(title: String, items: [CategoryInfo])] = [
        ("Trabajo", [c("Ingresos", "banknote.fill", 0x2F9E6E), c("Salario", "banknote.fill", 0x2F9E6E), c("Nómina", "banknote.fill", 0x2F9E6E), c("Bono", "star.fill", 0x2F9E6E), c("Propinas", "hands.clap.fill", 0x2F9E6E)]),
        ("Por cuenta propia", [c("Freelance", "laptopcomputer", 0x1F8F8A), c("Negocio", "storefront.fill", 0x1F8F8A), c("Ventas", "tag.fill", 0x1F8F8A)]),
        ("Inversiones y otros", [c("Intereses", "percent", 0x3E8E41), c("Dividendos", "chart.line.uptrend.xyaxis", 0x3E8E41), c("Alquiler recibido", "key.fill", 0x3E8E41), c("Reembolsos", "arrow.uturn.backward.circle.fill", 0x3E8E41), c("Regalos recibidos", "gift.fill", 0x3E8E41), c("Otros ingresos", "ellipsis.circle.fill", 0x3E8E41)]),
    ]

    static var expense: [CategoryInfo] { expenseSections.flatMap(\.items) }
    static var income: [CategoryInfo] { incomeSections.flatMap(\.items) }
    static var all: [CategoryInfo] { expense + income }
    /// Names that existed before the catalog, which saved data and budgets may already use.
    static let legacyNames = ["Alimentación", "Transporte", "Hogar", "Salud", "Entretenimiento", "Servicios", "Compras", "Ingresos", "Vivienda", "Hogar y servicios", "Vida y ocio", "Educación", "Salario", "Nómina", "Transferencia"]

    /// The categories used most often in `transactions` for one kind of entry, most used first. Ties go alphabetically.
    static func frequent(_ transactions: [Tx], income: Bool, limit: Int = 4) -> [String] {
        var counts: [String: Int] = [:]
        for tx in transactions where (tx.amount >= 0) == income { counts[tx.category, default: 0] += 1 }
        let ranked = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        return ranked.prefix(limit).map(\.key)
    }

    /// Budget line names. Not offered in pickers, but old data and budgets use them, so icon and color must still resolve.
    private static let budgetLineNames = [c("Hogar y servicios", "bolt.fill", 0x8B6FD8, "Hogar y servicios"), c("Vida y ocio", "sparkles", 0x12A5A5, "Vida y ocio")]
    private static let byName: [String: CategoryInfo] = Dictionary((all + budgetLineNames).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    static func info(_ name: String) -> CategoryInfo? { byName[name] }

    /// Categories counted by one budget line: the line's own name plus every category filed under it.
    static func budgetCategories(for line: String) -> [String] {
        [line] + (expense + budgetLineNames).filter { $0.budgetGroup == line && $0.name != line }.map(\.name)
    }

    /// Quick-pick tags shown under the tag field.
    static let tagSuggestions: [(title: String, tags: [String])] = [
        ("Frecuencia", ["Recurrente", "Único", "Anual"]),
        ("Tipo", ["Necesidad", "Capricho", "Inversión", "Deuda", "Reembolsable"]),
        ("Contexto", ["Trabajo", "Familia", "Pareja", "Viaje", "Casa", "Negocio"]),
        ("Impuestos", ["Deducible", "Factura"]),
    ]
}

/// Category picker with sections. `income` picks the income list, false the expense list, nil both.
struct CategoryPicker: View {
    let title: LocalizedStringKey
    @Binding var selection: String
    var income: Bool? = false
    private var sections: [(title: String, items: [CategoryInfo])] {
        switch income { case .some(true): Catalog.incomeSections; case .some(false): Catalog.expenseSections; case .none: Catalog.expenseSections + Catalog.incomeSections }
    }
    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(sections, id: \.title) { section in
                Section(LocalizedStringKey(section.title)) {
                    ForEach(section.items) { item in
                        Label(LocalizedStringKey(item.name), systemImage: item.icon).tag(item.name)
                    }
                }
            }
        }
        .pickerStyle(.navigationLink)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }
}

/// Tappable tag suggestions that write into a comma separated tag field.
struct TagSuggestions: View {
    @Binding var text: String
    @Environment(\.cuadraTheme) private var theme
    private var current: [String] { text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Catalog.tagSuggestions.flatMap(\.tags), id: \.self) { tag in
                    let name = tr(tag)
                    let on = current.contains(name)
                    Button {
                        var tags = current
                        if on { tags.removeAll { $0 == name } } else { tags.append(name) }
                        text = tags.joined(separator: ", ")
                    } label: {
                        Text(LocalizedStringKey(tag)).font(.ui(.footnote, .medium)).padding(.horizontal, 12).frame(minHeight: 36)
                            .background(on ? theme.orange.opacity(0.2) : theme.raised, in: Capsule())
                            .overlay(Capsule().stroke(on ? theme.orange : Color.clear, lineWidth: 1))
                            .foregroundStyle(theme.ink)
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}
