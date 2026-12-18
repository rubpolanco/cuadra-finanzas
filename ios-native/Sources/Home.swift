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
        background(theme.surface).clipShape(RoundedRectangle(cornerRadius: radius)).overlay(RoundedRectangle(cornerRadius: radius).stroke(theme.line))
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
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @Binding var selection: Int
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var showAdd = false
    @State private var addIncome = false
    @State private var showSettings = false
    @State private var showAddAccount = false
    @State private var showTransfer = false
    @State private var showDebt = false
    @State private var showCommand = false
    @State private var paying: Debt?
    @State private var reconciling: Account?
    @State private var animatedAvailable = 0.0
    private let onNavy = Color(hex: 0xA9BBD6)

    private var available: Double {
        if !store.accounts.isEmpty { return store.accountsTotalDOP }
        return store.transactions.reduce(0) { $0 + store.converted($1.amount, from: $1.currency) }
    }
    private func monthStats() -> (income: Double, spent: Double) {
        let key = Fmt.month.string(from: Date())
        var income = 0.0, spent = 0.0
        for tx in store.transactions where tx.occurredOn.hasPrefix(key) {
            let value = store.converted(abs(tx.amount), from: tx.currency)
            if tx.amount >= 0 { income += value } else { spent += value }
        }
        return (income, spent)
    }

    var body: some View {
        let stats = monthStats()
        let upcoming = upcomingEvents(store, days: 45)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    brandBar
                    monthHeader
                    if store.syncFailed || store.pendingCount > 0 { syncBanner }
                    if store.signedIn && !store.isDemo && store.accounts.isEmpty { onboardingCard }
                    hero(stats: stats, next: upcoming.first).stagger(1)
                    actionStrip.stagger(2)
                    if !store.accounts.isEmpty { accountsDeck.stagger(3) }
                    if let next = upcoming.first { nextPayment(next).stagger(4) }
                    let week = upcoming.filter { $0.date <= (Calendar.current.date(byAdding: .day, value: 7, to: Calendar.current.startOfDay(for: Date())) ?? Date()) }
                    if !week.isEmpty { weekCard(week).stagger(5) }
                    if !store.transactions.isEmpty { recentCard.stagger(6) }
                    NetWorthCard().stagger(7)
                    ForecastCard()
                }
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24)
            }
            .background(theme.paper.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await store.load() }
            .onAppear { withAnimation(.easeOut(duration: 1.1)) { animatedAvailable = available } }
            .onChange(of: available) { _, newValue in withAnimation(.easeOut(duration: 0.8)) { animatedAvailable = newValue } }
            .sheet(isPresented: $showAdd) { AddTransactionSheet(isIncome: addIncome) }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showAddAccount) { AddAccountSheet() }
            .sheet(isPresented: $showTransfer) { TransferSheet() }
            .sheet(isPresented: $showDebt) { DebtSheet(item: nil) }
            .sheet(item: $paying) { debt in PayDebtSheet(debt: debt) }
            .sheet(isPresented: $showCommand) { CommandPaletteSheet(selection: $selection, onNewTransaction: { addIncome = false; showAdd = true }, onOpenSettings: { showSettings = true }) }
            .sheet(item: $reconciling) { account in ReconcileSheet(account: account) }
        }
    }

    private var brandBar: some View {
        HStack(spacing: 8) {
            BrandLockup()
            Spacer()
            Button { showCommand = true } label: { Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink).frame(width: 44, height: 44) }.accessibilityLabel("Buscar")
            Button { showSettings = true } label: {
                Text(store.greetingInitial).font(.ui(.subheadline, .bold)).foregroundStyle(theme.accent).frame(width: 40, height: 40).background(theme.raised).clipShape(RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.line))
            }.accessibilityLabel("Cuenta y ajustes")
        }
    }
    private var monthHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(Spanish.monthYear.string(from: Date()).capitalizedFirst).font(.sora(size: 30)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            Text(Spanish.weekdayDay.string(from: Date())).font(.ui(.footnote)).foregroundStyle(theme.muted)
        }
    }
    private var syncBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: store.pendingCount > 0 ? "arrow.triangle.2.circlepath" : "wifi.slash").foregroundStyle(theme.orange)
            Group {
                if store.pendingCount > 0 { Text("\(store.pendingCount) cambios pendientes de subir. Se sincronizan al volver la conexión.") } else { Text("Sin conexión. Mostrando tus últimos datos guardados.") }
            }.font(.ui(.footnote)).foregroundStyle(theme.ink)
            Spacer()
            Button("Reintentar") { Task { await store.load() } }.font(.ui(.footnote, .semibold)).frame(minHeight: 44)
        }.padding(.horizontal, 14).background(theme.raised).clipShape(RoundedRectangle(cornerRadius: 12))
    }
    private var onboardingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "wallet.pass.fill").font(.title2).foregroundStyle(theme.accent)
            Text("Comencemos con tu primera cuenta").font(.ui(.headline)).foregroundStyle(theme.ink)
            Text("Agrega una cuenta para ver tus saldos en el panorama general.").font(.ui(.subheadline)).foregroundStyle(theme.muted)
            HStack(spacing: 10) {
                Button("Agregar cuenta") { showAddAccount = true }.buttonStyle(.borderedProminent).tint(theme.accent)
                Button("Registrar movimiento") { addIncome = false; showAdd = true }.buttonStyle(.bordered)
            }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading).card(theme)
    }

    private func hero(stats: (income: Double, spent: Double), next: Upcoming?) -> some View {
        let recent = Array(store.transactions.prefix(7).reversed())
        let peak = max(recent.map { abs($0.amount) }.max() ?? 1, 1)
        let day = max(1, Calendar.current.component(.day, from: Date()))
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Disponible hoy").font(.ui(.subheadline)).foregroundStyle(onNavy)
                Spacer()
                Button { selection = 5 } label: { Label("Ver flujo", systemImage: "arrow.right").labelStyle(TrailingIcon()).font(.ui(.subheadline, .semibold)).foregroundStyle(.white).frame(minHeight: 44) }
            }
            Text(moneyText(animatedAvailable)).font(.sora(size: 44)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText(value: animatedAvailable))
                .privacy(privateMode, radius: 8).accessibilityLabel("Disponible hoy \(moneyText(available))")
            HStack(spacing: 0) {
                statCell("Entró", "+" + moneyText(stats.income))
                Rectangle().fill(Color.white.opacity(0.16)).frame(width: 1)
                statCell("Salió", "−" + moneyText(stats.spent))
                Rectangle().fill(Color.white.opacity(0.16)).frame(width: 1)
                statCell("Balance del mes", (stats.income - stats.spent >= 0 ? "+" : "−") + moneyText(abs(stats.income - stats.spent)))
            }
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.16)))
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(recent) { tx in
                        RoundedRectangle(cornerRadius: 3).fill(tx.amount >= 0 ? Color(hex: 0x58A6F4) : Color(hex: 0xF28A43))
                            .frame(maxWidth: .infinity).frame(height: max(6, 52 * abs(tx.amount) / peak))
                    }
                }
                .frame(height: 56, alignment: .bottom)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.18)).frame(height: 1) }
                .accessibilityHidden(true)
                Text("Últimos 7 movimientos").font(.ui(.caption)).foregroundStyle(onNavy)
            }
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ritmo de gasto").font(.ui(.caption)).foregroundStyle(onNavy)
                    Text("\(moneyText(stats.spent / Double(day))) por día").font(.ui(.subheadline, .semibold)).foregroundStyle(.white).privacy(privateMode)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 3) {
                    Text("Próximo pago").font(.ui(.caption)).foregroundStyle(onNavy)
                    Text(next.map { moneyText($0.amount, currency: $0.currency) } ?? tr("Ninguno")).font(.ui(.subheadline, .semibold)).foregroundStyle(.white).privacy(privateMode)
                }
                Spacer()
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.navy).clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(theme.isDark ? 0.08 : 0)))
    }
    private func statCell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(onNavy).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.ui(.footnote, .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6).privacy(privateMode)
        }.padding(.horizontal, 10).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actionStrip: some View {
        HStack(spacing: 0) {
            action("plus", "Gasto", filled: true) { addIncome = false; showAdd = true }
            action("arrow.up.right", "Ingreso") { addIncome = true; showAdd = true }
            action("arrow.left.arrow.right", "Transferir") { showTransfer = true }
            action("building.columns", "Cuenta") { showAddAccount = true }
            action("creditcard", "Deuda") { showDebt = true }
        }
        .padding(.vertical, 12).card(theme)
    }
    private func action(_ icon: String, _ title: String, filled: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                    .background(filled ? theme.accent : theme.raised).foregroundStyle(filled ? Color.white : theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                Text(LocalizedStringKey(title)).font(.ui(.caption, .medium)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity)
        }.buttonStyle(Pressable())
    }

    private var accountsDeck: some View {
        VStack(alignment: .leading, spacing: 10) {
            header("Cuentas", action: "Ver cuentas") { selection = 7 }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(store.accounts) { account in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Text(monogram(account.institution)).font(.ui(.caption, .bold)).frame(width: 36, height: 36).background(theme.navy).foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 10))
                                Text(account.institution).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                                Spacer(minLength: 0)
                                Text(account.currency).font(.ui(.caption2, .medium)).foregroundStyle(theme.muted)
                            }
                            Text(moneyText(account.balance, currency: account.currency)).font(.sora(size: 22)).foregroundStyle(theme.ink).privacy(privateMode, radius: 6)
                            Text(account.name + (account.lastFour.map { " · \($0)" } ?? "")).font(.ui(.caption)).foregroundStyle(theme.muted).lineLimit(1)
                        }
                        .padding(16).frame(width: 220, alignment: .leading).card(theme)
                        .contextMenu { Button("Conciliar cuenta") { reconciling = account } }
                    }
                }
            }
        }
    }

    private func nextPayment(_ event: Upcoming) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "arrow.up.right").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.orange).frame(width: 40, height: 40).background(theme.orange.opacity(0.16)).clipShape(RoundedRectangle(cornerRadius: 12))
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
                        Text(event.title).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                        Text(event.detail).font(.ui(.caption)).foregroundStyle(theme.muted)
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
            ForEach(store.transactions.prefix(5)) { tx in
                Divider().overlay(theme.line)
                TransactionRow(tx: tx)
            }
        }.card(theme)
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
