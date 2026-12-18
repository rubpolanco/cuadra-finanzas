import SwiftUI

enum ShellSheet: Identifiable {
    case more, add, settings, shared, about
    var id: Self { self }
}

/// Pages: 0 inicio, 1 movimientos, 2 presupuesto, 3 plan, 4 deudas, 5 reportes, 6 recurrentes, 7 cuentas.
struct AppShell: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @State private var selection = UserDefaults.standard.integer(forKey: "cuadra.page")
    @State private var sheet: ShellSheet? = {
        switch UserDefaults.standard.string(forKey: "cuadra.sheet") {
        case "more": return .more
        case "about": return .about
        case "add": return .add
        case "settings": return .settings
        default: return nil
        }
    }()
    var body: some View {
        page
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                CuadraTabBar(selection: $selection, onAdd: { sheet = .add }, onMore: { sheet = .more })
            }
            .sensoryFeedback(.selection, trigger: selection)
            .sheet(item: $sheet) { item in
                switch item {
                case .more: MoreSheet(selection: $selection) { sheet = $0 }
                case .add: AddTransactionSheet(isIncome: false)
                case .settings: SettingsView()
                case .shared: SharedView()
                case .about: AboutView()
                }
            }
    }
    @ViewBuilder private var page: some View {
        switch selection {
        case 1: TransactionsView()
        case 2: BudgetsView()
        case 3: GoalsView()
        case 4: DebtsView()
        case 5: ReportsView()
        case 6: RecurringView()
        case 7: AccountsView(embedded: true)
        default: DashboardView(selection: $selection)
        }
    }
}

struct CuadraTabBar: View {
    @Binding var selection: Int
    let onAdd: () -> Void
    let onMore: () -> Void
    @Environment(\.cuadraTheme) private var theme
    private var moreActive: Bool { [2, 3, 4, 5, 6].contains(selection) }
    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            tab("Inicio", "house.fill", 0)
            tab("Movimientos", "list.bullet", 1)
            addButton
            tab("Cuentas", "building.columns.fill", 7)
            Button(action: onMore) { label("Más", "ellipsis", moreActive) }.buttonStyle(.plain).accessibilityAddTraits(moreActive ? .isSelected : [])
        }
        .padding(.horizontal, 6).padding(.top, 6)
        .background(.bar, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
    }
    private func tab(_ title: String, _ icon: String, _ tag: Int) -> some View {
        Button { selection = tag } label: { label(title, icon, selection == tag) }
            .buttonStyle(.plain).accessibilityAddTraits(selection == tag ? .isSelected : [])
    }
    private func label(_ title: String, _ icon: String, _ on: Bool) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: 19, weight: .semibold)).frame(width: 52, height: 30)
                .background(on ? theme.accent.opacity(0.14) : Color.clear, in: Capsule())
            Text(title).font(.ui(.caption2, .medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(on ? theme.accent : theme.muted)
        .frame(maxWidth: .infinity, minHeight: 49)
        .contentShape(Rectangle())
    }
    private var addButton: some View {
        Button(action: onAdd) {
            VStack(spacing: 2) {
                Image(systemName: "plus").font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 56, height: 56).background(theme.accent, in: Circle())
                    .shadow(color: theme.accent.opacity(0.35), radius: 10, x: 0, y: 4)
                    .offset(y: -14)
                Text("Agregar").font(.ui(.caption2, .medium)).foregroundStyle(theme.muted).offset(y: -14)
            }
            .frame(maxWidth: .infinity, minHeight: 49, alignment: .bottom)
        }
        .buttonStyle(.plain).accessibilityLabel("Agregar movimiento")
    }
}

struct MoreSheet: View {
    @Binding var selection: Int
    let open: (ShellSheet?) -> Void
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    private struct Entry: Identifiable { let id: String; let title: String; let detail: String; let icon: String; let page: Int?; let sheet: ShellSheet? }
    private let entries = [
        Entry(id: "p", title: "Presupuesto", detail: "Planifica cada peso", icon: "chart.pie.fill", page: 2, sheet: nil),
        Entry(id: "g", title: "Plan y metas", detail: "Ahorro con fecha", icon: "target", page: 3, sheet: nil),
        Entry(id: "d", title: "Deudas", detail: "Plan de pagos y progreso", icon: "creditcard.fill", page: 4, sheet: nil),
        Entry(id: "r", title: "Recurrentes", detail: "Cobros e ingresos programados", icon: "calendar.badge.clock", page: 6, sheet: nil),
        Entry(id: "rp", title: "Reportes", detail: "Patrones del mes", icon: "chart.bar.fill", page: 5, sheet: nil),
        Entry(id: "s", title: "Espacio compartido", detail: "Gastos del hogar", icon: "person.2.fill", page: nil, sheet: .shared),
        Entry(id: "a", title: "Ajustes", detail: "Tema, seguridad y respaldo", icon: "gearshape.fill", page: nil, sheet: .settings),
        Entry(id: "i", title: "Acerca de", detail: "Versión y Tech Connect", icon: "info.circle.fill", page: nil, sheet: .about),
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cuadra").font(.ui(.caption, .medium)).foregroundStyle(theme.muted)
                    Text("Más").font(.sora(size: 28))
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.muted).frame(width: 44, height: 44) }.accessibilityLabel("Cerrar")
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(entries) { entry in
                    Button {
                        if let page = entry.page { selection = page; dismiss() } else { open(entry.sheet) }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: entry.icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.accent)
                                .frame(width: 38, height: 38).background(theme.raised).clipShape(RoundedRectangle(cornerRadius: 11))
                            Text(entry.title).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                            Text(entry.detail).font(.ui(.caption)).foregroundStyle(theme.muted).multilineTextAlignment(.leading).lineLimit(2)
                        }
                        .padding(14).frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
                        .background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.line))
                    }.buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Image("TechConnectMark").resizable().scaledToFit().frame(width: 22, height: 22)
                Text("Cuadra by Tech Connect · v\(AppInfo.version) (\(AppInfo.build))").font(.ui(.caption)).foregroundStyle(theme.muted)
            }.frame(maxWidth: .infinity)
        }
        .padding(20)
        .background(theme.paper.ignoresSafeArea())
        .presentationBackground(theme.paper)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}
