import SwiftUI
import UniformTypeIdentifiers

@main
struct CuadraApp: App {
    @StateObject private var store = Store()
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
    @StateObject private var lock = AppLock()
    @Environment(\.scenePhase) private var phase
    var body: some View {
        let themeChoice = AppTheme(rawValue: themeRaw) ?? .system
        let resolved = CuadraTheme.resolve(themeChoice, system: systemScheme)
        Group {
            if store.isDemo || store.signedIn {
                MainTabsView()
            } else {
                LoginView()
            }
        }
        .environment(\.cuadraTheme, resolved)
        .environment(\.locale, Locale(identifier: "es_DO"))
        .preferredColorScheme(resolved.isDark ? .dark : .light)
        .overlay { if lock.locked || (lock.enabled && phase != .active) { LockView { Task { await lock.unlock() } }.environment(\.cuadraTheme, resolved).transition(.opacity) } }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .background { lock.lockIfNeeded(); Task { await store.flushOutbox() } }
            if newPhase == .active, lock.locked { Task { await lock.unlock() } }
            if newPhase == .active, store.signedIn { Task { await store.syncIfDue() } }
        }
        .task { await store.syncIfDue() }
        .task { await lock.unlock() }
    }
}

struct MainTabsView: View {
    @Environment(\.cuadraTheme) var theme
    @State private var selection = 0
    var body: some View {
        TabView(selection: $selection) {
            DashboardView(selection: $selection).tag(0).tabItem { Label("Inicio", systemImage: "house.fill") }
            TransactionsView().tag(1).tabItem { Label("Movimientos", systemImage: "list.bullet") }
            BudgetsView().tag(2).tabItem { Label("Presupuesto", systemImage: "chart.pie.fill") }
            GoalsView().tag(3).tabItem { Label("Metas", systemImage: "target") }
            DebtsView().tag(4).tabItem { Label("Deudas", systemImage: "creditcard.fill") }
            ReportsView().tabItem { Label("Reportes", systemImage: "chart.bar.fill") }.tag(5)
            RecurringView().tabItem { Label("Recurrentes", systemImage: "calendar") }.tag(6)
        }
        .tint(theme.accent)
        .sensoryFeedback(.impact(weight: .light), trigger: selection)
    }
}

struct LoginView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @State private var email = ""
    @State private var password = ""
    @State private var signUpMode = false
    @State private var showPassword = false
    @State private var errorText: String?
    @State private var busy = false
    var body: some View {
        ZStack {
            theme.paper.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    brandPanel
                    formPanel
                }
            }
        }
    }
    private var brandPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image("BrandMark")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                Text("cuadra").font(.sora(size: 24, .bold)).foregroundStyle(.white)
            }
            Text("Tu dinero,\nen orden.").font(.sora(size: 38, .bold)).foregroundStyle(.white)
            Text("Saldos, presupuesto, deudas y metas en una sola vista — pensados para la República Dominicana.").foregroundStyle(Color(hex: 0xAEBFD6)).lineSpacing(4)
            VStack(alignment: .leading, spacing: 10) {
                trustRow(icon: "lock.shield.fill", text: "Cada cuenta ve únicamente sus propios registros")
                trustRow(icon: "banknote.fill", text: "Sin credenciales bancarias: Cuadra no mueve dinero")
                trustRow(icon: "icloud.fill", text: "Respaldo privado en la nube")
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [theme.navy, Color(hex: 0x12376F)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
    private func trustRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) { Image(systemName: icon).foregroundStyle(Color(hex: 0x7DB6F7)); Text(text).font(.ui(.subheadline)).foregroundStyle(Color(hex: 0xE6EEFB)) }
    }
    private var formPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(signUpMode ? "Crea tu espacio privado" : "Bienvenido de nuevo")
                .font(.sora(size: 26, .bold)).foregroundStyle(theme.ink)
            Picker("Modo", selection: $signUpMode) {
                Text("Iniciar sesión").tag(false)
                Text("Crear cuenta").tag(true)
            }.pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 6) {
                Text("Correo electrónico").font(.ui(.caption, .semibold)).foregroundStyle(theme.muted)
                TextField("tu@correo.com", text: $email).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().padding(.horizontal, 12).frame(height: 48).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.line))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Contraseña").font(.ui(.caption, .semibold)).foregroundStyle(theme.muted)
                HStack {
                    Group { if showPassword { TextField("Mínimo 12 caracteres", text: $password) } else { SecureField("Mínimo 12 caracteres", text: $password) } }
                    Button { showPassword.toggle() } label: { Image(systemName: showPassword ? "eye.slash" : "eye") }
                }
                .padding(.horizontal, 10).background(theme.surface).overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.line))
                if signUpMode { Text("Mínimo 12 caracteres.").font(.ui(.caption)).foregroundStyle(theme.muted) }
            }
            if let errorText {
                Text(errorText).font(.ui(.footnote)).foregroundStyle(Color(hex: 0xB83A3A)).frame(maxWidth: .infinity, alignment: .leading).padding(12).background(Color(hex: 0xFFF0F0)).clipShape(RoundedRectangle(cornerRadius: 10))
            }
            Button {
                Task { await submit() }
            } label: {
                Group { if busy { ProgressView().tint(.white) } else { Text(signUpMode ? "Crear cuenta" : "Iniciar sesión").fontWeight(.semibold) } }
                    .frame(maxWidth: .infinity).padding(.vertical, 14).background(theme.accent).foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 12))
            }.disabled(busy || email.isEmpty || password.count < 12)
            Button("Explorar la demostración") {
                store.enterDemo()
                Task { await store.load() }
            }.frame(maxWidth: .infinity).foregroundStyle(theme.accent)
            Text("Los valores de demostración son ilustrativos y nunca se mezclan con tu cuenta.").font(.ui(.caption)).foregroundStyle(theme.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            Spacer(minLength: 24)
        }
        .padding(24)
        .background(theme.surface)
    }
    private func submit() async {
        busy = true; errorText = nil; defer { busy = false }
        do {
            try await store.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password, signUp: signUpMode)
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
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
                Section("Tema") {
                    Picker("Tema", selection: $themeRaw) {
                        ForEach(AppTheme.allCases, id: \.self) { option in Text(option.label).tag(option.rawValue) }
                    }.pickerStyle(.segmented)
                }
                Section("Tipos de cambio") {
                    ForEach(["USD", "EUR", "GBP", "CAD"], id: \.self) { code in
                        HStack { Text(code); Spacer(); TextField(code, text: Binding(get: { ratesText[code] ?? "" }, set: { ratesText[code] = $0 })).keyboardType(.decimalPad).frame(width: 100).multilineTextAlignment(.trailing) }
                    }
                    Button("Guardar tasas") { for code in ["USD", "EUR", "GBP", "CAD"] { if let value = Double(ratesText[code] ?? ""), value > 0 { Store.rates[code] = value } }; Store.persistRates() }
                }
                Section("Respaldo en la nube") {
                    LabeledContent("Última sincronización", value: lastSync == 0 ? "Nunca" : Date(timeIntervalSince1970: lastSync).formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Locale(identifier: "es_DO"))))
                    if store.pendingCount > 0 { Text("\(store.pendingCount) cambios esperan conexión para subirse.").font(.footnote).foregroundStyle(theme.muted) }
                    Button("Sincronizar ahora") { Task { await store.load() } }
                    if let backupURL { ShareLink("Exportar copia completa (JSON)", item: backupURL) }
                    if !store.isDemo { Button("Restaurar desde copia") { showRestore = true } }
                }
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
                        HStack { VStack(alignment: .leading) { Text(rule.merchantContains).fontWeight(.semibold); Text(rule.category).font(.ui(.caption)).foregroundStyle(.secondary) }; Spacer(); Button(role: .destructive) { Task { await store.deleteRule(rule) } } label: { Image(systemName: "trash") } }
                    }
                    Button("Nueva regla") { showRuleSheet = true }
                }
                Section("Cuenta") {
                    if store.isDemo {
                        Text("Modo demostración").foregroundStyle(theme.muted)
                    } else {
                        LabeledContent("Usuario", value: store.client.userId ?? "—")
                    }
                }
            }
            .navigationTitle("Ajustes")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .bottomBar) {
                    Button(role: .destructive) { store.signOutAll() } label: { Text("Cerrar sesión") }
                }
            }
            .sheet(isPresented: $showRuleSheet) { RuleSheet() }
            .onAppear { backupURL = store.backupFile() }
            .fileImporter(isPresented: $showRestore, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                Task {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url), let count = await store.restore(from: data) { backupNote = "Restauradas \(count) filas. Se sincronizan con tu cuenta." } else { backupNote = "El archivo no es una copia válida de Cuadra." }
                }
            }
            .alert("Respaldo", isPresented: Binding(get: { backupNote != nil }, set: { if !$0 { backupNote = nil } })) { Button("OK") { backupNote = nil } } message: { Text(backupNote ?? "") }
            .onAppear { for code in ["USD", "EUR", "GBP", "CAD"] where ratesText[code] == nil { ratesText[code] = "\(Store.rates[code] ?? 1)" } }
        }
    }
}
