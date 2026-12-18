import SwiftUI

enum ShellSheet: Identifiable {
    case more, add, settings, shared, about, profile
    var id: Self { self }
}

/// Pages: 0 inicio, 1 movimientos, 2 presupuesto, 3 plan, 4 deudas, 5 reportes, 6 recurrentes, 7 cuentas.
struct AppShell: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @State private var selection = UserDefaults.standard.integer(forKey: "cuadra.page")
    @AppStorage("cuadra.namePrompted") private var namePrompted = false
    @State private var askName = false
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
        ZStack {
            page
                .id(selection)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 10)).combined(with: .scale(scale: 0.99)), removal: .opacity))
        }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task {
                guard store.signedIn, !store.isDemo, !namePrompted else { return }
                await store.client.fetchUserEmail()
                if (store.client.fullName ?? "").isEmpty { askName = true } else { namePrompted = true }
            }
            .sheet(isPresented: $askName) { NamePromptSheet() }
            .animation(.spring(response: 0.38, dampingFraction: 0.86), value: selection)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                CuadraTabBar(selection: $selection, onAdd: { sheet = .add }, onMore: { sheet = .more })
            }
            .sensoryFeedback(.selection, trigger: selection)
            .onChange(of: selection) { _, page in Diagnostics.shared.record("screen", ["page": String(page)]) }
            .sensoryFeedback(.impact(weight: .medium), trigger: sheet == .add)
            .sheet(item: $sheet) { item in
                switch item {
                case .more: MoreSheet(selection: $selection) { sheet = $0 }
                case .add: AddTransactionSheet(isIncome: false)
                case .settings: SettingsView()
                case .shared: SharedView()
                case .about: AboutView()
                case .profile: ProfileView()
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
    @Namespace private var pill
    private var moreActive: Bool { [2, 3, 4, 5, 6].contains(selection) }
    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            tab("Inicio", "house.fill", 0)
            tab("Movimientos", "list.bullet", 1)
            addButton
            tab("Cuentas", "building.columns.fill", 7)
            Button(action: onMore) { label("Más", "ellipsis", moreActive, tag: 99) }.buttonStyle(Pressable(scale: 0.9)).accessibilityAddTraits(moreActive ? .isSelected : [])
        }
        .padding(.horizontal, 6).padding(.top, 6)
        .background(theme.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            // Hairline stops short of the raised button so no line cuts through it.
            HStack(spacing: 0) {
                Rectangle().fill(theme.line).frame(height: 1)
                Color.clear.frame(width: 88, height: 1)
                Rectangle().fill(theme.line).frame(height: 1)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture(count: 2).onEnded { onAdd() })
        .animation(.spring(response: 0.35, dampingFraction: 0.78), value: selection)
    }
    private func tab(_ title: String, _ icon: String, _ tag: Int) -> some View {
        Button { selection = tag } label: { label(title, icon, selection == tag, tag: tag) }
            .buttonStyle(Pressable(scale: 0.9)).accessibilityAddTraits(selection == tag ? .isSelected : [])
    }
    private func label(_ title: String, _ icon: String, _ on: Bool, tag: Int) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: 19, weight: .semibold)).frame(width: 56, height: 30)
                .background {
                    if on { Capsule().fill(theme.accent.opacity(0.14)).matchedGeometryEffect(id: "pill", in: pill) }
                }
            Text(LocalizedStringKey(title)).font(.ui(.caption2, .medium)).lineLimit(1).minimumScaleFactor(0.8)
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
                    .overlay(Circle().stroke(theme.surface, lineWidth: 6).padding(-3))
                    .shadow(color: theme.accent.opacity(0.35), radius: 10, x: 0, y: 5)
                    .offset(y: -18)
                Text("Agregar").font(.ui(.caption2, .medium)).foregroundStyle(theme.muted).offset(y: -18)
            }
            .frame(maxWidth: .infinity, minHeight: 49, alignment: .bottom)
        }
        .buttonStyle(Pressable(scale: 0.9)).accessibilityLabel("Agregar movimiento").accessibilityHint("Toca dos veces la barra inferior para agregar rápido")
    }
}

struct MoreSheet: View {
    @Binding var selection: Int
    let open: (ShellSheet?) -> Void
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: Store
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
            Button { open(.profile) } label: {
                HStack(spacing: 14) {
                    AvatarBadge(name: store.displayName, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.displayName).font(.ui(.headline)).foregroundStyle(theme.ink)
                        Text(store.profileSubtitle).font(.ui(.footnote)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                    Spacer()
                    Text("\(Money.base) · \(Money.symbol)").font(.ui(.caption, .semibold)).foregroundStyle(theme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 5).background(theme.raised).clipShape(Capsule())
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.muted)
                }
                .padding(14).frame(maxWidth: .infinity)
                .background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
            }.buttonStyle(Pressable(scale: 0.98)).accessibilityLabel("Perfil")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(entries) { entry in
                    Button {
                        if let page = entry.page { selection = page; dismiss() } else { open(entry.sheet) }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: entry.icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.accent)
                                .frame(width: 38, height: 38).background(theme.raised).clipShape(RoundedRectangle(cornerRadius: 11))
                            Text(LocalizedStringKey(entry.title)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                            Text(LocalizedStringKey(entry.detail)).font(.ui(.caption)).foregroundStyle(theme.muted).multilineTextAlignment(.leading).lineLimit(2)
                        }
                        .padding(14).frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
                        .background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.line)).shadow(color: .black.opacity(0.06), radius: 6, y: 2)
                    }.buttonStyle(Pressable(scale: 0.97))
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
