import SwiftUI

enum ShellSheet: Hashable, Identifiable {
    case add, addIncome, settings, shared, about, profile, chat, calendar, creditCards, subscriptions, summary, review, loans, cashFlow, yearSummary, netWorth, debtPlan, paycheck, unusual, plan
    /// A form sheet opened by a launch argument, for the screenshot workflow.
    case shot(String)
    var id: Self { self }
}

/// Opens a form sheet on the first demo record, so the screenshot workflow can reach sheets that need an item.
struct ShotSheet: View {
    static let names: Set<String> = ["pagar", "aportar", "transferir", "conciliar", "editar", "recurrente", "deuda", "cuenta", "meta", "backtap", "applepay", "simular", "comandos", "nombre", "clave", "importar", "monedas", "moneda-nueva", "oferta", "prestamo", "regla", "presupuesto-editar", "pago-cuentas", "informe", "calculadora", "dividir", "reglas", "reglas-previa", "revisar", "hogar-presupuesto", "recibo-visor", "recibos", "inusuales-ajustes", "pago-ajustes"]
    let name: String
    @EnvironmentObject var store: Store
    var body: some View {
        switch name {
        case "pagar": if let debt = store.debts.first { PayDebtSheet(debt: debt) }
        case "aportar": if let goal = store.goals.first { GoalContributeSheet(goal: goal) }
        case "transferir": TransferSheet()
        case "conciliar": if let account = store.accounts.first { ReconcileSheet(account: account) }
        case "editar": if let tx = store.transactions.first { EditTransactionSheet(tx: tx) }
        case "recurrente": RecurringSheet(item: store.recurringItems.first)
        case "deuda": DebtSheet(item: store.debts.first)
        case "cuenta": AddAccountSheet()
        case "backtap": NavigationStack { BackTapGuideView() }
        case "applepay": NavigationStack { ApplePayGuideView() }
        case "importar": NavigationStack { ImportView() }
        case "nombre": NamePromptSheet()
        case "clave": ChangePasswordSheet()
        case "monedas": NavigationStack { CurrencySettingsView() }
        case "moneda-nueva": AddCurrencySheet()
        case "regla": RuleSheet()
        case "presupuesto-editar": BudgetEditSheet()
        case "informe": ReportBuilderView()
        case "calculadora": LoanCalculatorView()
        case "dividir": if let tx = store.transactions.first { SplitSheet(tx: tx) }
        case "reglas": NavigationStack { RulesView() }
        case "reglas-previa": RetroApplySheet { _ in }
        case "revisar": NavigationStack { ReviewInboxView() }
        case "hogar-presupuesto": ScrollView { HouseholdBudgetSection(householdId: store.activeHouseholdId ?? "").padding(16) }.background(AuroraBackground())
        case "recibo-visor": ShotReceipts(viewer: true)
        case "recibos": ShotReceipts(viewer: false)
        case "inusuales-ajustes": NavigationStack { UnusualSettingsView() }
        case "pago-ajustes": PaycheckSettingsSheet()
        case "pago-cuentas": SettleRecordSheet(payment: SettleUp.Payment(from: "", to: "demo-member", cents: 310_000))
        case "oferta": LocalOfferSheet(offer: LocalOffer(transactions: 42, accounts: 3, total: 61))
        case "prestamo": AddLoanSheet()
        case "simular": if let debt = store.debts.first { PayoffSheet(debt: debt) }
        case "comandos": CommandPaletteSheet(selection: .constant(0), onNewTransaction: {}, onOpenSettings: {})
        default: AddGoalSheet()
        }
    }
}

/// Pages reachable from the More tab.
enum MorePage: Int, Hashable {
    case budgets = 2, goals = 3, debts = 4, reports = 5, recurring = 6
}

/// Pages: 0 inicio, 1 movimientos, 2 presupuesto, 3 plan, 4 deudas, 5 reportes, 6 recurrentes, 7 cuentas.
/// Native tab tags: 0, 1, 50 (add action), 7, 99 (more).
struct AppShell: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @State private var tab = 0
    @State private var morePath: [MorePage] = []
    @AppStorage("cuadra.namePrompted") private var namePrompted = false
    @State private var askName = false
    @State private var sheet: ShellSheet? = {
        switch UserDefaults.standard.string(forKey: "cuadra.sheet") {
        case "about": return .about
        case "chat": return .chat
        case "calendar": return .calendar
        case "tarjetas": return .creditCards
        case "suscripciones": return .subscriptions
        case "resumen": return .summary
        case "add": return .add
        case "settings": return .settings
        case "review": return .review
        case "loans": return .loans
        case "flujo": return .cashFlow
        case "patrimonio": return .netWorth
        case "plan-pago": return .debtPlan
        case "plan": return .plan
        case "plan-de-tu-pago": return .paycheck
        case "inusuales": return .unusual
        case "anual": return .yearSummary
        case "shared": return .shared
        case "profile": return .profile
        case let name? where ShotSheet.names.contains(name): return .shot(name)
        default: return nil
        }
    }()

    /// Page number the rest of the app uses; setting it routes to the right tab.
    private var page: Binding<Int> {
        Binding(
            get: { tab == 99 ? (morePath.last?.rawValue ?? 99) : tab },
            set: { go($0) }
        )
    }
    private func go(_ page: Int) {
        if let more = MorePage(rawValue: page) { morePath = [more]; tab = 99 }
        else if page == 99 { morePath = []; tab = 99 }
        else { tab = page }
    }

    var body: some View {
        TabView(selection: $tab) {
            DashboardView(selection: page)
                .tabItem { Label("Inicio", systemImage: "house.fill") }.tag(0)
            TransactionsView()
                .tabItem { Label("Movimientos", systemImage: "list.bullet") }.tag(1)
            Color.clear
                .tabItem { Label("Agregar", systemImage: "plus.circle.fill") }.tag(50)
            AccountsView(embedded: true)
                .tabItem { Label("Cuentas", systemImage: "building.columns.fill") }.tag(7)
            MoreView(path: $morePath, open: { sheet = $0 })
                .tabItem { Label("Más", systemImage: "ellipsis.circle.fill") }.tag(99)
        }
        .tint(theme.accent)
        // Keep the primary navigation surface translucent so the iOS 26 tab bar
        // can render its native Liquid Glass treatment over the dashboard.
        // Settings already gets this from its navigation sheet; the main shell
        // needs the equivalent toolbar configuration explicitly.
        .toolbarBackground(.regularMaterial, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(theme.isDark ? .dark : .light, for: .tabBar)
        .minimizeTabBarOnScroll()
        .task {
            // Launch arguments arrive as strings, so read the number with integer(forKey:).
            store.seedForShots()
            let saved = UserDefaults.standard.integer(forKey: "cuadra.page")
            if saved != 0 { go(saved) }
            guard store.signedIn, !store.isDemo, !namePrompted else { return }
            await store.client.fetchUserEmail()
            if (store.client.fullName ?? "").isEmpty { askName = true } else { namePrompted = true }
        }
        .onChange(of: tab) { old, new in
            if new == 50 { tab = old; sheet = .add; return }
            Diagnostics.shared.record("screen", ["page": String(new)])
        }
        .sensoryFeedback(.selection, trigger: tab)
        .onReceive(QuickAddRouter.shared.$pendingIncome) { income in
            guard let income, store.isActive || store.isDemo else { return }
            sheet = income ? .addIncome : .add
            QuickAddRouter.shared.pendingIncome = nil
        }
        .onReceive(AskRouter.shared.$pending) { destination in
            guard let destination else { return }
            switch destination.target { case .sheet(let next): sheet = next; case .page(let number): go(number) }
            AskRouter.shared.pending = nil
        }
        .onReceive(NotificationRouter.shared.$pending) { target in
            guard let target, store.isActive || store.isDemo else { return }
            sheet = target
            NotificationRouter.shared.pending = nil
        }
        .sheet(isPresented: $askName) { NamePromptSheet() }
        .sheet(item: $sheet) { item in
            switch item {
            case .add: AddTransactionSheet(isIncome: false)
            case .addIncome: AddTransactionSheet(isIncome: true)
            case .settings: SettingsView()
            case .shared: SharedView()
            case .about: AboutView()
            case .profile: ProfileView()
            case .chat: ChatView()
            case .calendar: BillCalendarView()
            case .creditCards: CreditCardCenterView()
            case .subscriptions: SubscriptionsView()
            case .summary: MonthSummaryView()
            case .yearSummary: YearSummaryView()
            case .review: WeekReviewView()
            case .loans: LoansView()
            case .cashFlow: CashFlowView()
            case .debtPlan: PayoffPlanView()
            case .paycheck: PaycheckPlanView()
            case .unusual: UnusualView()
            case .netWorth: NetWorthView()
            case .plan: MoneyPlanView()
            case .shot(let name): ShotSheet(name: name)
            }
        }
    }
}

struct MoreView: View {
    @Binding var path: [MorePage]
    let open: (ShellSheet?) -> Void
    @Environment(\.cuadraTheme) private var theme
    @EnvironmentObject var store: Store
    private struct Entry: Identifiable { let id: String; let title: String; let detail: String; let icon: String; let page: MorePage?; let sheet: ShellSheet? }
    private func entryColor(_ id: String) -> Color {
        switch id {
        case "g", "cash": return theme.incomeText
        case "d", "dp": return theme.dangerText
        case "rp", "cal": return theme.orange
        case "r": return theme.accent
        case "ln", "s": return theme.incomeText
        default: return theme.accent
        }
    }
    private let planning = [
        Entry(id: "p", title: "Presupuesto", detail: "Planifica tu dinero", icon: "chart.pie.fill", page: .budgets, sheet: nil),
        Entry(id: "pc", title: "Plan de tu pago", detail: "Reparte tu próximo pago", icon: "banknote.fill", page: nil, sheet: .paycheck),
        Entry(id: "g", title: "Plan y metas", detail: "Ahorro con fecha", icon: "target", page: .goals, sheet: nil),
        Entry(id: "d", title: "Deudas", detail: "Plan de pagos y progreso", icon: "creditcard.fill", page: .debts, sheet: nil),
        Entry(id: "nw", title: "Patrimonio", detail: "Activos, deudas e historial", icon: "chart.xyaxis.line", page: nil, sheet: .netWorth),
        Entry(id: "r", title: "Recurrentes", detail: "Cobros e ingresos programados", icon: "calendar.badge.clock", page: .recurring, sheet: nil),
        Entry(id: "rp", title: "Reportes", detail: "Patrones del mes", icon: "chart.bar.fill", page: .reports, sheet: nil),
    ]
    private var loanEntries: [Entry] {
        LentAndOwed.enabled ? [Entry(id: "ln", title: "Prestado y debido", detail: "Lo que prestaste y lo que debes", icon: "person.2.fill", page: nil, sheet: .loans)] : []
    }
    private let app = [
        Entry(id: "sum", title: "Resumen del mes", detail: "Cómo te fue y a dónde se fue", icon: "chart.line.uptrend.xyaxis", page: nil, sheet: .summary),
        Entry(id: "yr", title: "Resumen del año", detail: "Totales y exportación", icon: "calendar", page: nil, sheet: .yearSummary),
        Entry(id: "wk", title: "Revisión semanal", detail: "Tu semana en dos minutos", icon: "calendar.badge.checkmark", page: nil, sheet: .review),
        Entry(id: "sub", title: "Suscripciones", detail: "Cobros que se repiten", icon: "arrow.triangle.2.circlepath", page: nil, sheet: .subscriptions),
        Entry(id: "cal", title: "Calendario financiero", detail: "Ingresos, pagos y vencimientos", icon: "calendar", page: nil, sheet: .calendar),
        Entry(id: "cards", title: "Tarjetas", detail: "Cortes, vencimientos y saldos", icon: "creditcard.fill", page: nil, sheet: .creditCards),
        Entry(id: "cash", title: "Flujo de caja", detail: "Tu saldo previsto", icon: "chart.line.uptrend.xyaxis", page: nil, sheet: .cashFlow),
        Entry(id: "plan", title: "Plan de dinero", detail: "Qué pasa después y qué hacer", icon: "point.3.connected.trianglepath.dotted", page: nil, sheet: .plan),
        Entry(id: "dp", title: "Plan de pago", detail: "Cuándo terminas de pagar tus deudas", icon: "calendar.badge.checkmark", page: nil, sheet: .debtPlan),
        Entry(id: "c", title: "Pregunta a Cuadra", detail: "Respuestas sobre tus datos", icon: "sparkles", page: nil, sheet: .chat),
        Entry(id: "s", title: "Espacio compartido", detail: "Gastos del hogar", icon: "person.2.fill", page: nil, sheet: .shared),
        Entry(id: "a", title: "Ajustes", detail: "Tema, seguridad y respaldo", icon: "gearshape.fill", page: nil, sheet: .settings),
        Entry(id: "i", title: "Acerca de", detail: "Versión y Tech Connect", icon: "info.circle.fill", page: nil, sheet: .about),
    ]
    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Button { open(.profile) } label: {
                        HStack(spacing: 14) {
                            AvatarBadge(name: store.displayName, size: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.displayName).font(.ui(.headline)).foregroundStyle(theme.ink)
                                Text(store.profileSubtitle).font(.ui(.footnote)).foregroundStyle(theme.muted).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }.padding(.vertical, 6)
                    }.listRowBackground(RowGlass()).accessibilityLabel("Perfil")
                }
                Section("Planificar") { ForEach(planning) { row($0) } }
                Section("Cuenta y app") { ForEach(app + loanEntries) { row($0) } }
                Section { TechConnectFooter().listRowBackground(Color.clear) }
            }
            .scrollContentBackground(.hidden)
            .listStyle(.insetGrouped)
            .scrollIndicators(.hidden)
            .background(AuroraBackground())
            .navigationTitle("Más")
            .navigationDestination(for: MorePage.self) { page in
                switch page {
                case .budgets: BudgetsView()
                case .goals: GoalsView()
                case .debts: DebtsView()
                case .reports: ReportsView()
                case .recurring: RecurringView()
                }
            }
        }
    }
    @ViewBuilder private func row(_ entry: Entry) -> some View {
        let label = HStack(spacing: 14) {
            Image(systemName: entry.icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 32, height: 32).background(entryColor(entry.id), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(LocalizedStringKey(entry.title)).font(.ui(.body)).foregroundStyle(theme.ink)
                Text(LocalizedStringKey(entry.detail)).font(.ui(.caption)).foregroundStyle(theme.muted)
            }
        }
        if let page = entry.page {
            NavigationLink(value: page) { label }.listRowBackground(RowGlass())
        } else {
            Button { open(entry.sheet) } label: {
                HStack { label; Spacer(); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
            }.listRowBackground(RowGlass())
        }
    }
}
