import SwiftUI
import UniformTypeIdentifiers

@main
struct CuadraApp: App {
    @StateObject private var store = Store()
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
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var systemScheme
    @AppStorage("cuadra.theme") private var themeRaw = AppTheme.system.rawValue
    @AppStorage("cuadra.lang") private var langRaw = AppLanguage.current.rawValue
    @StateObject private var lock = AppLock()
    @Environment(\.scenePhase) private var phase
    @State private var showSplash = true
    var body: some View {
        let themeChoice = AppTheme(rawValue: themeRaw) ?? .system
        let resolved = CuadraTheme.resolve(themeChoice, system: systemScheme)
        Group {
            if store.isDemo || store.signedIn {
                AppShell()
            } else {
                LoginView()
            }
        }
        .environment(\.cuadraTheme, resolved)
        .environment(\.locale, (AppLanguage(rawValue: langRaw) ?? .english).locale)
        .preferredColorScheme(resolved.isDark ? .dark : .light)
        .overlay { if showSplash { SplashView().transition(.opacity) } }
        .task { try? await Task.sleep(nanoseconds: 1_000_000_000); withAnimation(.easeOut(duration: 0.45)) { showSplash = false } }
        .overlay { if lock.locked || (lock.enabled && phase != .active) { LockView { Task { await lock.unlock() } }.environment(\.cuadraTheme, resolved).transition(.opacity) } }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .background { lock.lockIfNeeded(); Task { await store.flushOutbox(); await Diagnostics.shared.flushIfDue() } }
            if newPhase == .active, lock.locked { Task { await lock.unlock() } }
            if newPhase == .active, store.signedIn { Task { await store.syncIfDue() } }
        }
        .task { if store.isDemo { await store.load() } else { await store.syncIfDue() } }
        .task { await lock.unlock() }
    }
}

struct SettingsView: View {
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
    @AppStorage("cuadra.lastSync") private var lastSync = 0.0
    @AppStorage("cuadra.lock") private var lockOn = false
    @AppStorage("cuadra.reminders") private var remindersOn = false
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var ratesText: [String: String] = [:]
    private var csvText: String {
        let header = "date,description,category,account,amount,currency,reviewed"
        let rows = store.transactions.map { "\($0.occurredOn),\($0.merchant),\($0.category),\($0.accountName),\($0.amount),\($0.currency),\($0.reviewed ? "yes" : "no")" }
        return ([header] + rows).joined(separator: "\n")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Idioma") {
                    Picker("Idioma", selection: $langRaw) { ForEach(AppLanguage.allCases) { Text($0.label).tag($0.rawValue) } }.pickerStyle(.segmented)
                }
                Section("Tema") {
                    Picker("Tema", selection: $themeRaw) {
                        ForEach(AppTheme.allCases, id: \.self) { option in Text(LocalizedStringKey(option.label)).tag(option.rawValue) }
                    }.pickerStyle(.segmented)
                }
                Section("Tipos de cambio") {
                    ForEach(["USD", "EUR", "GBP", "CAD"], id: \.self) { code in
                        HStack { Text(code); Spacer(); TextField(code, text: Binding(get: { ratesText[code] ?? "" }, set: { ratesText[code] = $0 })).keyboardType(.decimalPad).frame(width: 100).multilineTextAlignment(.trailing) }
                    }
                    Button("Guardar tasas") { for code in ["USD", "EUR", "GBP", "CAD"] { if let value = Double(ratesText[code] ?? ""), value > 0 { Store.rates[code] = value } }; Store.persistRates() }
                }
                Section("Respaldo en la nube") {
                    LabeledContent("Última sincronización", value: lastSync == 0 ? tr("Nunca") : Date(timeIntervalSince1970: lastSync).formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(AppLanguage.current.locale)))
                    if store.pendingCount > 0 { Text("\(store.pendingCount) cambios esperan conexión para subirse.").font(.footnote).foregroundStyle(theme.muted) }
                    Button("Sincronizar ahora") { Task { await store.load() } }
                    if let backupURL { ShareLink("Exportar copia completa (JSON)", item: backupURL) }
                    if !store.isDemo { Button("Restaurar desde copia") { showRestore = true } }
                }
                Section {
                    Toggle("Compartir diagnósticos anónimos", isOn: $diagnostics)
                    if let diagFile = Diagnostics.shared.exportFile() { ShareLink("Exportar diagnósticos", item: diagFile) }
                } header: { Text("Diagnósticos") } footer: { Text("Informes de fallos y uso básico, sin datos financieros ni tu correo.") }
                Section("Seguridad") {
                    Toggle("Bloqueo con Face ID", isOn: $lockOn)
                    Toggle("Recordatorios de pagos", isOn: $remindersOn).onChange(of: remindersOn) { _, on in Task { await Reminders.toggle(on, store: store) } }
                }
                Section("Privacidad") { Toggle("Ocultar montos", isOn: $privateMode) }
                Section("Datos") {
                    ShareLink(item: csvText) { Label("Exportar movimientos (CSV)", systemImage: "square.and.export") }
                }
                Section("Reglas de movimientos") {
                    if store.rules.isEmpty { Text("Sin reglas todavía").foregroundStyle(theme.muted) }
                    ForEach(Array(store.rules.enumerated()), id: \.offset) { _, rule in
                        HStack { VStack(alignment: .leading) { Text(rule.merchantContains).fontWeight(.semibold); Text(tr(rule.category)).font(.ui(.caption)).foregroundStyle(.secondary) }; Spacer(); Button(role: .destructive) { Task { await store.deleteRule(rule) } } label: { Image(systemName: "trash") } }
                    }
                    Button("Nueva regla") { showRuleSheet = true }
                }
                Section { NavigationLink { AboutContent() } label: { Label("Acerca de Cuadra", systemImage: "info.circle") } }
                Section("Cuenta") {
                    if store.isDemo {
                        Text("Modo demostración").foregroundStyle(theme.muted)
                    } else {
                        LabeledContent("Correo", value: store.client.userEmail ?? tr("Sin correo"))
                    }
                }
                Section { Button("Cerrar sesión", role: .destructive) { store.signOutAll() } }
            }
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
                    if let data = try? Data(contentsOf: url), let count = await store.restore(from: data) { backupNote = trf("Restauradas %lld filas. Se sincronizan con tu cuenta.", count) } else { backupNote = tr("El archivo no es una copia válida de Cuadra.") }
                }
            }
            .alert("Respaldo", isPresented: Binding(get: { backupNote != nil }, set: { if !$0 { backupNote = nil } })) { Button("OK") { backupNote = nil } } message: { Text(backupNote ?? "") }
            .onAppear { for code in ["USD", "EUR", "GBP", "CAD"] where ratesText[code] == nil { ratesText[code] = "\(Store.rates[code] ?? 1)" } }
        }
    }
}
