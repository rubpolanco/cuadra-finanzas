import SwiftUI
import UniformTypeIdentifiers

@main
struct CuadraApp: App {
    @UIApplicationDelegateAdaptor(CuadraAppDelegate.self) private var appDelegate
    @StateObject private var store = Store.shared
    init() {
        Diagnostics.shared.start()
        let bar = UINavigationBarAppearance()
        bar.configureWithDefaultBackground()
        bar.largeTitleTextAttributes = [.font: UIFont.brand("Sora", size: 32, weight: 700)]
        bar.titleTextAttributes = [.font: UIFont.brand("Sora", size: 17, weight: 600)]
        UINavigationBar.appearance().standardAppearance = bar
        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithTransparentBackground()
        scrolled.largeTitleTextAttributes = bar.largeTitleTextAttributes
        UINavigationBar.appearance().scrollEdgeAppearance = scrolled
    }
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
        }
    }
}

struct RootView: View {
    @MainActor static func applyWindowStyle(_ code: Int) {
        let style: UIUserInterfaceStyle = code == 1 ? .light : (code == 2 ? .dark : .unspecified)
        for scene in UIApplication.shared.connectedScenes {
            (scene as? UIWindowScene)?.windows.forEach { $0.overrideUserInterfaceStyle = style }
        }
    }

    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var systemScheme
    @AppStorage("cuadra.theme") private var themeRaw = AppTheme.system.rawValue
    @AppStorage("cuadra.lang") private var langRaw = AppLanguage.current.rawValue
    @StateObject private var lock = AppLock()
    @Environment(\.scenePhase) private var phase
    @State private var showSplash = true
    @AppStorage(AppLocale.setupKey) private var setupDone = false
    @AppStorage(AppLocale.countryKey) private var countryRaw = AppLocale.country
    /// Anyone who already has an account, demo data or a chosen currency skips the first-run screen.
    private var hasHistory: Bool { store.signedIn || store.isDemo || store.isLocal || UserDefaults.standard.object(forKey: "cuadra.base") != nil }
    var body: some View {
        let inApp = store.isDemo || store.signedIn || (store.isLocal && !store.wantsSignIn)
        let loginShown = !inApp
        let themeChoice = loginShown ? AppTheme.dark : (AppTheme(rawValue: themeRaw) ?? .system)
        let resolved = CuadraTheme.resolve(themeChoice, system: systemScheme)
        // 0 follow the system, 1 light, 2 dark. Sheets do not always inherit preferredColorScheme, so the window itself is set too.
        let styleCode = loginShown ? 2 : (themeChoice == .system ? 0 : (resolved.isDark ? 2 : 1))
        Group {
            if !setupDone && !hasHistory {
                RegionSetupView { setupDone = true }
            } else if inApp {
                AppShell()
            } else {
                LoginView()
            }
        }
        .onAppear { if hasHistory && !setupDone { setupDone = true } }
        .task(id: styleCode) { Self.applyWindowStyle(styleCode) }
        .sheet(item: $store.localOffer) { offer in LocalOfferSheet(offer: offer).environment(\.cuadraTheme, resolved) }
        .onOpenURL { url in if let income = QuickActions.isIncome(url: url) { QuickAddRouter.shared.request(income: income) } }
        .environment(\.cuadraTheme, resolved)
        .environment(\.locale, AppLocale.locale(language: AppLanguage(rawValue: langRaw) ?? .english, country: countryRaw))
        // Login keeps a navy header, so it is always dark: a light status bar stays readable on it.
        .preferredColorScheme(loginShown ? .dark : (themeChoice == .system ? nil : (resolved.isDark ? .dark : .light)))
        .overlay { if showSplash { SplashView().transition(.opacity) } }
        .task { try? await Task.sleep(nanoseconds: 2_000_000_000); withAnimation(.easeOut(duration: 0.45)) { showSplash = false } }
        .overlay { if lock.locked || (lock.enabled && phase != .active) { LockView { Task { await lock.unlock() } }.environment(\.cuadraTheme, resolved).transition(.opacity) } }
        .onChange(of: phase) { oldPhase, newPhase in
            Diagnostics.shared.sessionActive(newPhase != .background)
            // Files are encrypted once the phone locks, so save before that, not after the 1.5 s debounce.
            if newPhase == .inactive { store.persist() }
            if newPhase == .background { lock.didLeave(); Task { await withBackgroundTime("cuadra.flush") { await store.flushOutbox(); await Diagnostics.shared.flushIfDue() } } }
            if newPhase == .active, oldPhase == .background { lock.lockOnReturn() }
            if newPhase == .active, lock.locked { Task { await lock.unlock() } }
            if newPhase == .active, store.signedIn { Task { await store.syncIfDue() } }
            if newPhase == .active { Task { await MonthSummaryReminder.schedule(); await WeekReviewReminder.schedule() } }
            if newPhase == .active { Task { await QuickPresets.ingest(into: store, defaults: WidgetSnapshot.groupDefaults) } }
            if newPhase == .active, store.isActive { Task { await store.refreshRatesIfDue() } }
        }
        .task { if store.isDemo { await store.load() } else { await store.syncIfDue() } }
        .task { await lock.unlock() }
    }
}

struct SettingsView: View {
    @AppStorage(GlassLevel.key) private var glassLevel = GlassLevel.standard
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @AppStorage("cuadra.lang") private var langRaw = AppLanguage.current.rawValue
    @AppStorage("cuadra.diagnostics") private var diagnostics = true
    @AppStorage("cuadra.theme") private var themeRaw = AppTheme.system.rawValue
    @Environment(\.dismiss) private var dismiss
    @State private var showRuleSheet = false
    @State private var backupURL: URL?
    @State private var showRestore = false
    @State private var backupNote: String?
    @State private var pendingRestore: PendingRestore?
    @State private var showRestoreConfirm = false
    @State private var signOutRequest = false
    @State private var confirmDelete = false
    @State private var confirmErase = false
    @State private var deleteError: String?
    @AppStorage("cuadra.lastSync") private var lastSync = 0.0
    @AppStorage("cuadra.lock") private var lockOn = false
    @AppStorage(LockGrace.key) private var lockGrace = 0
    @AppStorage(RoundUp.onKey) private var roundOn = false
    @AppStorage(RoundUp.goalKey) private var roundGoal = ""
    @AppStorage("cuadra.reminders") private var remindersOn = false
    @AppStorage(BudgetAlerts.key) private var budgetAlertsOn = false
    @AppStorage(MonthSummaryReminder.key) private var monthSummaryOn = false
    @AppStorage(WeekReviewReminder.key) private var weekReviewOn = false
    @AppStorage("cuadra.private") private var privateMode = false
    private var csvText: String {
        let header = "date,description,category,account,amount,currency,reviewed"
        let rows = store.transactions.map { "\($0.occurredOn),\($0.merchant),\($0.category),\($0.accountName),\($0.amount),\($0.currency),\($0.reviewed ? "yes" : "no")" }
        return ([header] + rows).joined(separator: "\n")
    }
    var body: some View {
        NavigationStack {
            Form {
                if !store.isDemo && !store.isLocal {
                    Section {
                        HStack(spacing: 14) {
                            AvatarBadge(name: store.displayName, size: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.displayName).font(.ui(.headline)).foregroundStyle(theme.ink)
                                Text(store.client.userEmail ?? "").font(.ui(.caption)).foregroundStyle(theme.muted)
                            }
                        }.padding(.vertical, 4)
                    }.listRowBackground(RowGlass())
                }
                Section("Idioma") {
                    Picker("Idioma", selection: $langRaw) { ForEach(AppLanguage.allCases) { Text($0.label).tag($0.rawValue) } }.pickerStyle(.segmented)
                }.listRowBackground(RowGlass())
                Section("Tema") {
                    Picker("Tema", selection: $themeRaw) {
                        ForEach(AppTheme.allCases, id: \.self) { option in Text(LocalizedStringKey(option.label)).tag(option.rawValue) }
                    }.pickerStyle(.segmented)
                }.listRowBackground(RowGlass())
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text("Cristal líquido"); Spacer(); Text(LocalizedStringKey(GlassLevel.name(glassLevel))).foregroundStyle(theme.muted) }
                        Slider(value: Binding(get: { Double(glassLevel) }, set: { glassLevel = Int($0.rounded()) }), in: 0...3, step: 1)
                            .accessibilityLabel("Cristal líquido").accessibilityValue(LocalizedStringKey(GlassLevel.name(glassLevel)))
                    }
                } header: { Text("Apariencia") } footer: { Text("Cambia botones y chips. Las barras del sistema siguen el ajuste de iOS.") }.listRowBackground(RowGlass())
                Section("Atajos") {
                    NavigationLink { BackTapGuideView() } label: { Label("Toque trasero y atajos", systemImage: "hand.tap.fill").labelStyle(.tile(0x8B5CF6)) }
                    NavigationLink { ApplePayGuideView() } label: { Label("Pagos con Apple Pay", systemImage: "creditcard.fill").labelStyle(.tile(0x14998C)) }
                }.listRowBackground(RowGlass())
                Section("Moneda") { NavigationLink { CurrencySettingsView() } label: { LabeledContent("Moneda y tasas", value: Money.base) } }.listRowBackground(RowGlass())
                Section("Respaldo en la nube") {
                    LabeledContent("Última sincronización", value: lastSync == 0 ? tr("Nunca") : Date(timeIntervalSince1970: lastSync).formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(AppLanguage.current.locale)))
                    if store.pendingCount > 0 { Text("\(store.pendingCount) cambios esperan conexión para subirse.").font(.footnote).foregroundStyle(theme.muted) }
                    Button { Task { await store.load() } } label: { Label("Sincronizar ahora", systemImage: "arrow.triangle.2.circlepath").labelStyle(.tile(0x2F7DE1)) }
                    if let backupURL { ShareLink("Exportar copia completa (JSON)", item: backupURL) }
                    if !store.isDemo { Button("Restaurar desde copia") { showRestore = true } }
                }.listRowBackground(RowGlass())
                Section {
                    Toggle(isOn: $diagnostics) { Label("Compartir diagnósticos anónimos", systemImage: "waveform.path.ecg").labelStyle(.tile(0x14998C)) }
                    if let diagFile = Diagnostics.shared.exportFile() { ShareLink("Exportar diagnósticos", item: diagFile) }
                } header: { Text("Diagnósticos") } footer: { Text("Informes de fallos y uso básico, sin datos financieros ni tu correo.") }.listRowBackground(RowGlass())
                Section {
                    if store.goals.isEmpty {
                        Text("Crea una meta de ahorro para usar esto.").foregroundStyle(theme.muted)
                    } else {
                        Picker("Meta que recibe el redondeo", selection: $roundGoal) {
                            Text("Elige una meta").tag("")
                            ForEach(store.goals) { goal in Text(goal.name).tag(goal.id ?? "") }
                        }
                        Toggle(isOn: $roundOn) { Label("Redondear gastos", systemImage: "arrow.up.forward.circle.fill").labelStyle(.tile(0x2F9E6E)) }.disabled(roundGoal.isEmpty)
                    }
                } header: { Text("Ahorro automático") } footer: { Text("Cada gasto se redondea al siguiente entero y la diferencia pasa a la meta. No cambia el gasto ni los saldos.") }.listRowBackground(RowGlass())
                Section("Seguridad") {
                    // The switch only moves after Face ID succeeds, so a phone with no passcode cannot show a lock that is not on.
                    Toggle(isOn: Binding(get: { lockOn }, set: { want in
                        Task {
                            guard await AppLock.confirm(tr("Confirma para cambiar el bloqueo")) else { return }
                            lockOn = want
                            WidgetSync.publish(store)
                        }
                    })) { Label("Bloqueo con Face ID", systemImage: "faceid").labelStyle(.tile(0x2F7DE1)) }
                    if lockOn {
                        // A longer grace weakens the lock, so it asks for Face ID like the switch does.
                        Picker("Volver a pedir", selection: Binding(get: { lockGrace }, set: { want in
                            Task {
                                if want > lockGrace { guard await AppLock.confirm(tr("Confirma para cambiar el bloqueo")) else { return } }
                                lockGrace = want
                            }
                        })) {
                            Text("Al salir de la app").tag(0)
                            Text("Después de 1 minuto").tag(60)
                            Text("Después de 5 minutos").tag(300)
                        }
                    }
                    Toggle(isOn: $remindersOn) { Label("Recordatorios de pagos", systemImage: "bell.fill").labelStyle(.tile(0xE0831F)) }.onChange(of: remindersOn) { _, on in Task { await Reminders.toggle(on, store: store) } }
                    Toggle(isOn: $budgetAlertsOn) { Label("Alertas de presupuesto", systemImage: "chart.pie.fill").labelStyle(.tile(0xDB2F5F)) }.onChange(of: budgetAlertsOn) { _, on in Task { await BudgetAlerts.toggle(on) } }
                    Toggle(isOn: $monthSummaryOn) { Label("Resumen mensual", systemImage: "chart.line.uptrend.xyaxis").labelStyle(.tile(0x2F7DE1)) }.onChange(of: monthSummaryOn) { _, on in Task { await MonthSummaryReminder.toggle(on) } }
                    Toggle(isOn: $weekReviewOn) { Label("Revisión semanal", systemImage: "calendar.badge.checkmark").labelStyle(.tile(0x14998C)) }.onChange(of: weekReviewOn) { _, on in Task { await WeekReviewReminder.toggle(on) } }
                }.listRowBackground(RowGlass())
                Section("Privacidad") { Toggle(isOn: $privateMode) { Label("Ocultar montos", systemImage: "eye.slash.fill").labelStyle(.tile(0x64748B)) } }.listRowBackground(RowGlass())
                Section("Datos") {
                    NavigationLink { ImportView() } label: { Label("Importar movimientos", systemImage: "square.and.arrow.down").labelStyle(.tile(0x2F7DE1)) }
                    ShareLink(item: csvText) { Label("Exportar movimientos (CSV)", systemImage: "square.and.export").labelStyle(.tile(0x2F9E6E)) }
                }.listRowBackground(RowGlass())
                Section("Reglas de movimientos") {
                    if store.rules.isEmpty { Text("Sin reglas todavía").foregroundStyle(theme.muted) }
                    ForEach(Array(store.rules.enumerated()), id: \.offset) { _, rule in
                        HStack { VStack(alignment: .leading) { Text(rule.merchantContains).fontWeight(.semibold); Text(tr(rule.category)).font(.ui(.caption)).foregroundStyle(.secondary) }; Spacer(); Button(role: .destructive) { Task { await store.deleteRule(rule) } } label: { Image(systemName: "trash") }.accessibilityLabel("Borrar regla") }
                    }
                    Button("Nueva regla") { showRuleSheet = true }
                }.listRowBackground(RowGlass())
                Section { NavigationLink { AboutContent() } label: { Label("Acerca de Cuadra", systemImage: "info.circle.fill").labelStyle(.tile(0x1D9BD1)) } }.listRowBackground(RowGlass())
                if store.isLocal {
                    Section {
                        Button { store.wantsSignIn = true; dismiss() } label: { Label("Crear cuenta o iniciar sesión", systemImage: "person.crop.circle.badge.plus") }
                        Button("Borrar datos de este iPhone", role: .destructive) { confirmErase = true }
                    } header: { Text("Datos en este iPhone") } footer: { Text("Sin cuenta, tus datos no salen de este iPhone. Si borras la app se pierden: guarda una copia completa de vez en cuando.") }.listRowBackground(RowGlass())
                }
                if store.hasPendingLocalData {
                    Section { Button("Subir datos locales a mi cuenta") { store.refreshLocalOffer(); dismiss() } } footer: { Text("Datos guardados en este iPhone antes de crear tu cuenta.") }.listRowBackground(RowGlass())
                }
                Section("Cuenta") {
                    if store.isDemo {
                        Text("Modo demostración").foregroundStyle(theme.muted)
                    } else if store.isLocal {
                        Text("Sin cuenta").foregroundStyle(theme.muted)
                    } else {
                        LabeledContent("Correo", value: store.client.userEmail ?? tr("Sin correo"))
                    }
                }.listRowBackground(RowGlass())
                if !store.isLocal { Section { Button("Cerrar sesión", role: .destructive) { signOutRequest = true } }.listRowBackground(RowGlass()) }
                if !store.isDemo && !store.isLocal {
                    Section { Button("Eliminar cuenta", role: .destructive) { confirmDelete = true } } footer: { Text("Borra tu cuenta y todos tus datos en la nube de forma permanente.") }.listRowBackground(RowGlass())
                }
                Section { TechConnectFooter().listRowBackground(Color.clear) }
            }
            .scrollContentBackground(.hidden)
            .listRowBackground(RowGlass())
            .background(AuroraBackground())
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .sheet(isPresented: $showRuleSheet) { RuleSheet() }
            .onAppear { backupURL = store.backupFile() }
            .fileImporter(isPresented: $showRestore, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                Task {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url), let preview = RestorePreview.read(data) { pendingRestore = PendingRestore(data: data, preview: preview); showRestoreConfirm = true } else { backupNote = tr("El archivo no es una copia válida de Cuadra.") }
                }
            }
            .confirmationDialog("¿Restaurar esta copia?", isPresented: $showRestoreConfirm, titleVisibility: .visible) {
                Button("Restaurar") {
                    guard let pending = pendingRestore else { return }
                    pendingRestore = nil
                    Task {
                        if let count = await store.restore(from: pending.data) { backupNote = trf(store.isLocal ? "Restauradas %lld filas en este iPhone." : "Restauradas %lld filas. Se sincronizan con tu cuenta.", count) } else { backupNote = tr("No se pudo restaurar. Tus datos no cambiaron.") }
                    }
                }
                Button("Cancelar", role: .cancel) { pendingRestore = nil }
            } message: { Text((pendingRestore?.preview.summary ?? "") + "\n\n" + tr("Antes de restaurar se guarda una copia de tus datos actuales en este iPhone.")) }
            .signOutFlow(trigger: $signOutRequest)
            .confirmationDialog("¿Borrar los datos de este iPhone?", isPresented: $confirmErase, titleVisibility: .visible) {
                Button("Borrar para siempre", role: .destructive) { dismiss(); store.eraseLocal() }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("Se borran tus cuentas, movimientos, deudas y metas de este iPhone. No se puede deshacer.") }
            .confirmationDialog("¿Eliminar tu cuenta?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Eliminar para siempre", role: .destructive) { Task { deleteError = await store.deleteAccount() } }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("Se borran tu cuenta y todos tus movimientos, cuentas, deudas y metas. No se puede deshacer.") }
            .alert("Error", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) { Button("OK") { deleteError = nil } } message: { Text(deleteError ?? "") }
            .alert("Respaldo", isPresented: Binding(get: { backupNote != nil }, set: { if !$0 { backupNote = nil } })) { Button("OK") { backupNote = nil } } message: { Text(backupNote ?? "") }
        }
    }
}
