import SwiftUI

enum Spanish {
    private static var cache: [String: DateFormatter] = [:]
    private static func make(es: String, en: String) -> DateFormatter {
        let lang = AppLanguage.current
        let format = lang == .spanish ? es : en
        let key = lang.rawValue + format
        if let hit = cache[key] { return hit }
        let f = DateFormatter(); f.locale = lang.locale; f.dateFormat = format
        cache[key] = f
        return f
    }
    static var monthYear: DateFormatter { make(es: "LLLL 'de' yyyy", en: "LLLL yyyy") }
    static var weekdayDay: DateFormatter { make(es: "EEEE d", en: "EEEE d") }
    static var dayMonth: DateFormatter { make(es: "d MMM", en: "MMM d") }
    static var monthShort: DateFormatter { make(es: "MMM", en: "MMM") }
    static var day: DateFormatter { make(es: "d", en: "d") }
}

extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

func friendlyDay(_ iso: String) -> String {
    guard let date = Fmt.day.date(from: iso) else { return iso }
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return tr("Hoy") }
    if calendar.isDateInYesterday(date) { return tr("Ayer") }
    return Spanish.dayMonth.string(from: date).replacingOccurrences(of: ".", with: "")
}

extension View {
    func card(_ theme: CuadraTheme, radius: CGFloat = 16) -> some View {
        glassCard(radius)
    }
}

struct Upcoming: Identifiable {
    let id: String; let date: Date; let title: String; let detail: String; let amount: Double; let currency: String; let debt: Debt?
}

@MainActor func upcomingEvents(_ store: Store, days: Int) -> [Upcoming] {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: Date())
    guard let limit = calendar.date(byAdding: .day, value: days, to: today) else { return [] }
    var out: [Upcoming] = []
    for debt in store.debts where debt.currentCents > 0 {
        guard let due = debt.dueDay else { continue }
        func occurrence(monthOffset: Int) -> Date? {
            var parts = calendar.dateComponents([.year, .month], from: today)
            parts.month = (parts.month ?? 1) + monthOffset
            guard let first = calendar.date(from: parts), let range = calendar.range(of: .day, in: .month, for: first) else { return nil }
            var dated = calendar.dateComponents([.year, .month], from: first)
            dated.day = min(due, range.count)
            return calendar.date(from: dated)
        }
        guard var next = occurrence(monthOffset: 0) else { continue }
        if next < today, let following = occurrence(monthOffset: 1) { next = following }
        if next <= limit { out.append(Upcoming(id: "debt-\(debt.id ?? debt.name)", date: next, title: debt.name, detail: "Vence", amount: debt.minimum, currency: debt.currency, debt: debt)) }
    }
    for item in store.recurringItems where item.active && item.type != "income" {
        guard let date = Fmt.day.date(from: item.nextOn), date >= today, date <= limit else { continue }
        out.append(Upcoming(id: "rec-\(item.id ?? item.name)", date: date, title: item.name, detail: "Recurrente", amount: item.amount, currency: item.currency, debt: nil))
    }
    return out.sorted { $0.date < $1.date }
}

struct DashboardView: View {
    @State private var scrollID: String?
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @Binding var selection: Int
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var showAdd = false
    @State private var confirmDiscard = false
    @State private var addIncome = false
    @State private var showSettings = false
    @State private var showProfile = false
    @State private var showAddAccount = false
    @State private var showTransfer = false
    @State private var showDebt = false
    @State private var showCommand = false
    @State private var showHomeCardSettings = false
    @State private var showReviewCenter = false
    @State private var paycheckPlacement: HomePaycheckPlacement = .top
    @State private var paying: Debt?
    @State private var reconciling: Account?
    @State private var animatedAvailable = 0.0
    @State private var scopeFilter: Scope?
    private var scoped: [Tx] { store.scoped(store.transactions, scopeFilter) }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let onNavy = Color(hex: 0xA9BBD6)

    private var available: Double {
        if !store.accounts.isEmpty { return store.accountsTotalBase }
        return store.transactions.reduce(0) { $0 + store.converted($1.amount, from: $1.currency) }
    }
    private func monthStats() -> (income: Double, spent: Double) {
        let totals = Aggregates.totals(scoped, monthPrefix: Fmt.month.string(from: Date())) { store.converted($0, from: $1) }
        return (totals.income, totals.spent)
    }

    var body: some View {
        let stats = monthStats()
        let upcoming = upcomingEvents(store, days: 45)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    monthHeader
                    if !store.scopes.isEmpty { ScopeFilterBar(selection: $scopeFilter) }
                    if !store.rejected.isEmpty { rejectedCard }
                    if store.syncFailed || store.pendingCount > 0 { syncBanner }
                    if store.storageFailed || !store.currenciesMissingRate.isEmpty { noticeCard }
                    let reviewSnapshot = ReviewCenterSnapshot.make(store: store)
                    if reviewSnapshot.total > 0 { ReviewCenterCard(snapshot: reviewSnapshot) { showReviewCenter = true }.stagger(2) }
                    if store.isActive && !store.isDemo && (store.accounts.isEmpty || store.transactions.isEmpty) { onboardingCard }
                    hero(stats: stats, next: upcoming.first).stagger(1)
                    actionStrip.stagger(2)
                    if let allowance = dailyAllowance { allowanceCard(allowance).stagger(2) }
                    if paycheckPlacement == .top || (paycheckPlacement == .afterAccounts && store.accounts.isEmpty) { paycheckCard }
                    SafeToSpendCard().stagger(2).id("safe")
                    UnusualCard().stagger(2).id("unusual")
                    if !store.accounts.isEmpty {
                        accountsDeck.stagger(3)
                        if paycheckPlacement == .afterAccounts { paycheckCard }
                    }
                    if let next = upcoming.first { nextPayment(next).stagger(4) }
                    let week = upcoming.filter { $0.date <= (Calendar.current.date(byAdding: .day, value: 7, to: Calendar.current.startOfDay(for: Date())) ?? Date()) }
                    if !week.isEmpty { weekCard(week).stagger(5) }
                    if store.transactions.contains(where: { $0.amount < 0 }) { topCategoriesCard.stagger(6) }
                    if !store.transactions.isEmpty { recentCard.stagger(6) }
                    if paycheckPlacement == .bottom { paycheckCard }
                    AskEntryCard().stagger(7)
                    CoachCard().stagger(7).id("coach")
                    NetWorthCard().stagger(7)
                    MoneyPlanCard().id("plan")
                    ForecastCard().id("forecast")
                }
                .scrollTargetLayout()
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24)
            }
            .scrollPosition(id: $scrollID, anchor: .top)
            .unusualRefresh()
            .onAppear { if let target = UserDefaults.standard.string(forKey: "cuadra.scroll"), ["coach", "safe", "paycheck", "unusual", "plan", "forecast"].contains(target) { scrollID = target } }
            .onAppear { paycheckPlacement = HomeCardPreferences.placement(uid: store.activeUid) }
            .onChange(of: store.activeUid) { _, uid in paycheckPlacement = HomeCardPreferences.placement(uid: uid) }
            .bottomFade()
            .background(AuroraBackground())
            .safeAreaInset(edge: .top, spacing: 0) {
                brandBar.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 8).frame(maxWidth: .infinity)
                    .background { Rectangle().fill(.regularMaterial).mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)).ignoresSafeArea(edges: .top) }
            }
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await store.load() }
            .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 1.1)) { animatedAvailable = available } }
            .onChange(of: available) { _, newValue in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.8)) { animatedAvailable = newValue } }
            .onChange(of: privateMode) { _, _ in WidgetSync.publish(store) }
            .sheet(isPresented: $showAdd) { AddTransactionSheet(isIncome: addIncome) }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showProfile) { ProfileView() }
            .sheet(isPresented: $showAddAccount) { AddAccountSheet() }
            .sheet(isPresented: $showTransfer) { TransferSheet() }
            .sheet(isPresented: $showDebt) { DebtSheet(item: nil) }
            .sheet(item: $paying) { debt in PayDebtSheet(debt: debt) }
            .sheet(isPresented: $showCommand) { CommandPaletteSheet(selection: $selection, onNewTransaction: { addIncome = false; showAdd = true }, onOpenSettings: { showSettings = true }) }
            .sheet(isPresented: $showHomeCardSettings) { HomeCardSettingsSheet(paycheckPlacement: $paycheckPlacement) }
            .sheet(isPresented: $showReviewCenter) { NavigationStack { ReviewInboxView() } }
            .sheet(item: $reconciling) { account in ReconcileSheet(account: account) }
        }
    }

    private var brandBar: some View {
        HStack(spacing: 8) {
            BrandLockup(showTagline: false)
            Spacer()
            Button { showCommand = true } label: { Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink).frame(width: 44, height: 44) }.accessibilityLabel("Buscar")
            Button { showHomeCardSettings = true } label: { Image(systemName: "rectangle.3.group").font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink).frame(width: 44, height: 44) }.accessibilityLabel("Ajustar inicio")
            Button { showProfile = true } label: { AvatarBadge(name: store.displayName, size: 40) }.accessibilityLabel("Perfil")
        }
    }

    private var paycheckCard: some View { PaycheckCard().stagger(2).id("paycheck") }
    private var monthHeader: some View {
        let month = Text(Spanish.monthYear.string(from: Date()).capitalizedFirst).font(.sora(size: 30)).foregroundStyle(theme.ink)
        let day = Text(Spanish.weekdayDay.string(from: Date())).font(.ui(.footnote)).foregroundStyle(theme.muted)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { month.lineLimit(1); Spacer(); day.lineLimit(1) }
            VStack(alignment: .leading, spacing: 2) { month; day }
        }
    }
    private var dailyAllowance: Aggregates.Allowance? {
        let key = Fmt.month.string(from: Date())
        let convert: Aggregates.Convert = { store.converted($0, from: $1) }
        let lines = store.budgets.filter { $0.plannedCents > 0 }
        let planned = Double(lines.reduce(0) { $0 + $1.plannedCents }) / 100
        let spent = lines.reduce(0.0) { $0 + Aggregates.spent(in: Catalog.budgetCategories(for: $1.category), monthPrefix: key, store.transactions, convert: convert) }
        let calendar = Calendar.current
        return Aggregates.allowance(planned: planned, spent: spent, today: calendar.component(.day, from: Date()), daysInMonth: calendar.range(of: .day, in: .month, for: Date())?.count ?? 30)
    }
    private func allowanceCard(_ allowance: Aggregates.Allowance) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(allowance.isOver ? "Presupuesto superado" : "Puedes gastar hoy").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted)
            if allowance.isOver {
                Label(trf("Te pasaste por %@ este mes.", moneyText(-allowance.remaining)), systemImage: "exclamationmark.triangle.fill").font(.ui(.title3, .bold)).foregroundStyle(theme.warnText)
            } else {
                Text(trf("%@ al día", moneyText(allowance.perDay))).font(.sora(size: 26, .bold)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                Text(trf("Te quedan %@ de tu presupuesto para %lld días.", moneyText(allowance.remaining), allowance.daysLeft)).font(.ui(.footnote)).foregroundStyle(theme.muted)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
        .accessibilityElement(children: .combine)
    }
    private var rejectedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(trf("%lld cambios no se pudieron guardar en tu cuenta. Siguen en este teléfono.", store.rejected.count), systemImage: "exclamationmark.triangle.fill")
                .font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
            if let reason = store.rejected.first?.reason { Text(reason).font(.ui(.caption)).foregroundStyle(theme.muted) }
            HStack(spacing: 12) {
                Button("Reintentar") { Task { await store.retryRejected() } }.buttonStyle(.borderedProminent).frame(minHeight: 44)
                Button("Descartar", role: .destructive) { confirmDiscard = true }.frame(minHeight: 44)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
        .confirmationDialog("¿Descartar estos cambios?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Descartar cambios", role: .destructive) { store.discardRejected() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Los movimientos que el servidor rechazó se borran de este teléfono. No se puede deshacer.") }
    }
    private var syncBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: store.pendingCount > 0 ? "arrow.triangle.2.circlepath" : "wifi.slash").foregroundStyle(theme.orange).accessibilityHidden(true)
            Group {
                if store.pendingCount > 0 { Text("\(store.pendingCount) cambios pendientes de subir. Se sincronizan al volver la conexión.") } else { Text("Sin conexión. Mostrando tus últimos datos guardados.") }
            }.font(.ui(.footnote)).foregroundStyle(theme.ink)
            Spacer()
            Button("Reintentar") { Task { await store.load() } }.font(.ui(.footnote, .semibold)).frame(minHeight: 44)
        }.padding(.horizontal, 14).background(theme.raised).clipShape(RoundedRectangle(cornerRadius: 12))
    }
    private var noticeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !store.currenciesMissingRate.isEmpty {
                Label(trf("Falta la tasa de cambio de %@. Se cuenta 1 a 1 hasta que la agregues en Moneda y tasas.", store.currenciesMissingRate.joined(separator: ", ")), systemImage: "exclamationmark.triangle.fill")
            }
            if store.storageFailed {
                Label(tr("No se pudieron guardar tus cambios pendientes en este dispositivo. Mantén la app abierta con conexión hasta que sincronice."), systemImage: "exclamationmark.triangle.fill")
            }
        }
        .font(.ui(.footnote)).foregroundStyle(theme.ink)
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
        .accessibilityElement(children: .combine)
    }
    private var onboardingCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Configura Cuadra en tres pasos").font(.sora(size: 20)).foregroundStyle(theme.ink).padding(.bottom, 6)
            step("building.columns.fill", "Agrega tu primera cuenta", "Banco, tarjeta o efectivo", done: !store.accounts.isEmpty) { showAddAccount = true }
            step("plus.circle.fill", "Registra un movimiento", "Un gasto o ingreso de hoy", done: !store.transactions.isEmpty) { addIncome = false; showAdd = true }
            step("chart.pie.fill", "Define tu presupuesto", "Cuánto quieres gastar por categoría", done: !store.budgets.isEmpty) { selection = 2 }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading).glassCard(22)
    }
    private func step(_ icon: String, _ title: String, _ detail: String, done: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(done ? theme.incomeText : theme.accent)
                    .frame(width: 42, height: 42).background((done ? theme.incomeText : theme.accent).opacity(0.14)).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                    Text(LocalizedStringKey(detail)).font(.ui(.caption)).foregroundStyle(theme.muted)
                }
                Spacer()
                Image(systemName: done ? "checkmark.circle.fill" : "chevron.right").font(.system(size: done ? 20 : 13, weight: .semibold)).foregroundStyle(done ? theme.incomeText : theme.muted)
            }.padding(.vertical, 6).contentShape(Rectangle())
        }.buttonStyle(Pressable(scale: 0.98))
    }

    private var topCategoriesCard: some View {
        let key = Fmt.month.string(from: Date())
        let rows = Array(Aggregates.spentByCategory(scoped.filter { $0.occurredOn.hasPrefix(key) }) { store.converted($0, from: $1) }.prefix(4))
        let peak = max(rows.first?.value ?? 1, 1)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Gasto por categoría").font(.ui(.headline)).foregroundStyle(theme.ink)
                Spacer()
                Button("Ver reportes") { selection = 5 }.font(.ui(.footnote, .semibold)).foregroundStyle(theme.accent)
            }
            if rows.isEmpty { Text("Sin gastos este mes.").font(.ui(.subheadline)).foregroundStyle(theme.muted) }
            ForEach(rows, id: \.name) { row in
                HStack(spacing: 12) {
                    CategoryTile(category: row.name, size: 36)
                    VStack(alignment: .leading, spacing: 6) {
                        if dynamicTypeSize.isAccessibilitySize {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(tr(row.name)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                                Text(moneyText(row.value)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode)
                            }
                        } else {
                            HStack { Text(tr(row.name)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink); Spacer(); Text(moneyText(row.value)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode) }
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(categoryColor(row.name).opacity(0.16))
                                Capsule().fill(categoryColor(row.name)).frame(width: geo.size.width * row.value / peak)
                            }
                        }.frame(height: 7)
                    }
                }
            }
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(22)
    }

    /// Spending per calendar day for the last seven days, oldest first. Display only.
    private func dailySpend() -> [Double] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<7).reversed().map { back in
            let key = Fmt.day.string(from: calendar.date(byAdding: .day, value: -back, to: today) ?? today)
            return store.transactions.filter { $0.occurredOn == key && $0.amount < 0 && $0.category != "Transferencia" }
                .reduce(0) { $0 + store.converted(-$1.amount, from: $1.currency) }
        }
    }

    private func hero(stats: (income: Double, spent: Double), next: Upcoming?) -> some View {
        let daily = dailySpend()
        let day = max(1, Calendar.current.component(.day, from: Date()))
        return VStack(alignment: .leading, spacing: 16) {
            let flow = Button { selection = 5 } label: { Label("Ver flujo", systemImage: "arrow.right").labelStyle(TrailingIcon()).font(.ui(.subheadline, .semibold)).foregroundStyle(.white).frame(minHeight: 44) }
            ViewThatFits(in: .horizontal) {
                HStack { Text("Disponible hoy").font(.ui(.subheadline)).foregroundStyle(onNavy).lineLimit(1); Spacer(); flow }
                VStack(alignment: .leading, spacing: 0) { Text("Disponible hoy").font(.ui(.subheadline)).foregroundStyle(onNavy); flow }
            }
            Text(moneyText(animatedAvailable)).font(.sora(size: 44)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.35).contentTransition(.numericText(value: animatedAvailable))
                .privacy(privateMode, radius: 8).accessibilityLabel("Disponible hoy \(moneyText(available))")
            let inTotal = "+" + moneyText(stats.income)
            let outTotal = "−" + moneyText(stats.spent)
            let net = stats.income - stats.spent
            let netTotal = (net >= 0 ? "+" : "−") + moneyText(abs(net))
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) { statCell("Entró", inTotal); statCell("Salió", outTotal); statCell("Balance del mes", netTotal) }
            } else {
                // One flat row: three tiles stacked made the card taller than the screen.
                HStack(alignment: .top, spacing: 0) {
                    statCell("Entró", inTotal, flat: true, first: true)
                    Rectangle().fill(Color.white.opacity(0.16)).frame(width: 1, height: 34).accessibilityHidden(true)
                    statCell("Salió", outTotal, flat: true)
                    Rectangle().fill(Color.white.opacity(0.16)).frame(width: 1, height: 34).accessibilityHidden(true)
                    statCell("Balance del mes", netTotal, flat: true)
                }
            }
            if daily.contains(where: { $0 > 0 }) { VStack(alignment: .leading, spacing: 8) {
                SpendSparkline(values: daily).frame(height: 56).accessibilityHidden(true)
                Text("Últimos 7 días").font(.ui(.caption)).foregroundStyle(onNavy)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(trf("Gasto de los últimos 7 días, hoy %@", moneyText(daily.last ?? 0))) }
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1)
            let pace = VStack(alignment: .leading, spacing: 3) {
                Text("Ritmo de gasto").font(.ui(.caption)).foregroundStyle(onNavy)
                Text("\(moneyText(stats.spent / Double(day))) por día").font(.ui(.subheadline, .semibold)).foregroundStyle(.white).privacy(privateMode)
            }
            let nextPay = VStack(alignment: .leading, spacing: 3) {
                Text("Próximo pago").font(.ui(.caption)).foregroundStyle(onNavy)
                Text(next.map { moneyText($0.amount, currency: $0.currency) } ?? tr("Ninguno")).font(.ui(.subheadline, .semibold)).foregroundStyle(.white).privacy(privateMode)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top) { pace; Spacer(); nextPay; Spacer() }
                VStack(alignment: .leading, spacing: 12) { pace; nextPay }
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x0E3A7A), Color(hex: 0x06162F)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(Color(hex: 0x2F7DE1).opacity(0.40)).frame(width: 240, height: 240).blur(radius: 60).offset(x: 130, y: -100)
                Circle().fill(theme.orange.opacity(0.20)).frame(width: 170, height: 170).blur(radius: 55).offset(x: -150, y: 150)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
        .elevation(.hero)
    }
    private func statCell(_ title: String, _ value: String, flat: Bool = false, first: Bool = false) -> some View {
        let text = VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(onNavy).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.ui(.footnote, .semibold)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6).privacy(privateMode)
        }.frame(maxWidth: .infinity, alignment: .leading)
        return Group {
            if flat {
                text.padding(.leading, first ? 0 : 12).padding(.trailing, 4)
            } else {
                // The card is always navy, so the tiles are a fixed light-on-dark tint instead of glass, which turns pale in the light theme.
                text.padding(.horizontal, 10).padding(.vertical, 10)
                    .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 1))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var actionStrip: some View {
        GlassGroup(spacing: 12) {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        action("plus", "Gasto", filled: true) { addIncome = false; showAdd = true }
                        action("arrow.up.right", "Ingreso") { addIncome = true; showAdd = true }
                        action("arrow.left.arrow.right", "Transferir") { showTransfer = true }
                        action("building.columns", "Cuenta") { showAddAccount = true }
                        action("creditcard", "Deuda") { showDebt = true }
                    }
                    .padding(.horizontal, 2)
                }
            } else {
                HStack(spacing: 0) {
                    action("plus", "Gasto", filled: true) { addIncome = false; showAdd = true }
                    action("arrow.up.right", "Ingreso") { addIncome = true; showAdd = true }
                    action("arrow.left.arrow.right", "Transferir") { showTransfer = true }
                    action("building.columns", "Cuenta") { showAddAccount = true }
                    action("creditcard", "Deuda") { showDebt = true }
                }
            }
        }
    }
    private func action(_ icon: String, _ title: String, filled: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            let content = VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 19, weight: .semibold)).frame(width: 56, height: 56)
                    .foregroundStyle(filled ? Color.white : theme.accent)
                    // The Button is the only interactive surface. A nested interactive glass effect can steal taps on iOS 26.
                    .glass(Circle(), tint: filled ? theme.orange : nil)
                Text(LocalizedStringKey(title)).font(.ui(.caption, .medium)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    content.frame(width: 86)
                } else {
                    content.frame(maxWidth: .infinity)
                }
            }
        }.buttonStyle(Pressable())
    }

    private func accountGradient(_ institution: String) -> [Color] {
        let palette: [(UInt32, UInt32)] = [(0x2F7DE1, 0x0B2B5A), (0x14998C, 0x064E4A), (0x5B7FB5, 0x1C3556), (0xE0831F, 0x78350F), (0x3F8FA6, 0x123C4D), (0x1D9BD1, 0x0C4A6E)]
        let pick = palette[institution.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % palette.count }]
        return [Color(hex: pick.0), Color(hex: pick.1)]
    }
    private var accountsDeck: some View {
        VStack(alignment: .leading, spacing: 10) {
            header("Cuentas", action: "Ver cuentas") { selection = 7 }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(store.accounts) { account in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Text(monogram(account.institution)).font(.ui(.caption, .bold)).frame(width: 36, height: 36).background(Color.white.opacity(0.18)).foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                Text(account.institution).font(.ui(.subheadline, .semibold)).foregroundStyle(.white)
                                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                Text(account.currency).font(.ui(.caption2, .semibold)).foregroundStyle(.white.opacity(0.85)).padding(.horizontal, 7).padding(.vertical, 3).background(Color.white.opacity(0.16), in: Capsule())
                            }
                            Text(moneyText(account.balance, currency: account.currency)).font(.sora(size: 24)).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(.white).privacy(privateMode, radius: 6)
                            Text(account.name + (account.lastFour.map { " · \($0)" } ?? "")).font(.ui(.caption)).foregroundStyle(.white.opacity(0.78))
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(16).frame(width: dynamicTypeSize.isAccessibilitySize ? 280 : 232, alignment: .leading)
                        .background(LinearGradient(colors: accountGradient(account.institution), startPoint: .topLeading, endPoint: .bottomTrailing))
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.18)))
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
                        .contextMenu { Button("Conciliar cuenta") { reconciling = account } }
                        .accessibilityElement(children: .combine)
                        .accessibilityAction(named: tr("Conciliar cuenta")) { reconciling = account }
                    }
                }
            }
        }
    }

    private func nextPayment(_ event: Upcoming) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "arrow.up.right").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.orange).frame(width: 40, height: 40).accessibilityHidden(true).background(theme.orange.opacity(0.16)).clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text("Próximo pago").font(.ui(.caption, .medium)).foregroundStyle(theme.muted)
                Text(event.title).font(.ui(.headline)).foregroundStyle(theme.ink)
                (Text(LocalizedStringKey(event.detail)) + Text(" \(Spanish.dayMonth.string(from: event.date).replacingOccurrences(of: ".", with: "")) · \(moneyText(event.amount, currency: event.currency))")).font(.ui(.subheadline)).foregroundStyle(theme.muted)
                if let debt = event.debt {
                    Button("Registrar pago") { paying = debt }.font(.ui(.subheadline, .semibold)).foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 44).background(theme.navy).clipShape(RoundedRectangle(cornerRadius: 12)).padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.orange.opacity(theme.isDark ? 0.12 : 0.09)).clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.orange.opacity(0.25)))
    }

    private func weekCard(_ events: [Upcoming]) -> some View {
        let total = events.reduce(0) { $0 + store.converted($1.amount, from: $1.currency) }
        return VStack(spacing: 0) {
            HStack {
                Text("Próximos 7 días").font(.ui(.headline)).foregroundStyle(theme.ink)
                Spacer()
                Text(moneyText(total)).font(.ui(.headline)).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode)
            }.padding(16)
            ForEach(events) { event in
                Divider().overlay(theme.line)
                HStack(spacing: 14) {
                    VStack(spacing: 0) {
                        Text(Spanish.day.string(from: event.date)).font(.sora(size: 17))
                        Text(Spanish.monthShort.string(from: event.date).replacingOccurrences(of: ".", with: "").uppercased()).font(.ui(.caption2, .semibold)).foregroundStyle(theme.muted)
                    }.foregroundStyle(theme.ink).frame(width: 46, height: 46).background(theme.raised).clipShape(RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(LocalizedStringKey(event.detail)).font(.ui(.caption)).foregroundStyle(theme.muted)
                    }
                    Spacer()
                    Text("−" + moneyText(event.amount, currency: event.currency)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode)
                }.padding(.horizontal, 16).padding(.vertical, 10)
            }
        }.card(theme)
    }

    private var recentCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("Movimientos", action: "Ver todos") { selection = 1 }.padding(16)
            ForEach(scoped.prefix(5)) { tx in
                Divider().overlay(theme.line)
                TransactionRow(tx: tx, scope: rowScope(tx))
            }
        }.card(theme)
    }

    private func rowScope(_ tx: Tx) -> Scope? {
        guard !store.scopes.isEmpty else { return nil }
        let scope = HouseholdView.scope(of: tx, map: store.scopes, accounts: store.accounts)
        return scope == .personal ? nil : scope
    }

    private func header(_ title: String, action: String, _ run: @escaping () -> Void) -> some View {
        HStack {
            Text(LocalizedStringKey(title)).font(.ui(.headline)).foregroundStyle(theme.ink)
            Spacer()
            Button(action: run) { Text(LocalizedStringKey(action)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.accent).frame(minHeight: 44) }
        }
    }
}

struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.title; configuration.icon }
    }
}

/// Seven-day spending line on the navy hero: orange stroke over a soft fill, last day marked.
struct SpendSparkline: View {
    @Environment(\.cuadraTheme) private var theme
    let values: [Double]
    var body: some View {
        GeometryReader { geo in
            let peak = max(values.max() ?? 1, 1)
            let step = values.count > 1 ? geo.size.width / CGFloat(values.count - 1) : geo.size.width
            let points = values.enumerated().map { CGPoint(x: CGFloat($0.offset) * step, y: geo.size.height - 6 - (geo.size.height - 12) * CGFloat($0.element / peak)) }
            ZStack {
                Path { p in
                    guard let first = points.first, let last = points.last else { return }
                    p.move(to: CGPoint(x: first.x, y: geo.size.height)); p.addLine(to: first)
                    points.dropFirst().forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: last.x, y: geo.size.height)); p.closeSubpath()
                }.fill(LinearGradient(colors: [theme.orange.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: first); points.dropFirst().forEach { p.addLine(to: $0) }
                }.stroke(theme.orange, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                if let last = points.last { Circle().fill(theme.orange).frame(width: 8, height: 8).position(last) }
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.18)).frame(height: 1) }
        }
    }
}
