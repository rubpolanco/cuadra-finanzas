import SwiftUI

struct CurrencyInfo: Identifiable {
    let code: String
    let name: String
    var id: String { code }
    /// The currency's name in the app language, from the system.
    static func name(_ code: String) -> String {
        let text = AppLanguage.current.locale.localizedString(forCurrencyCode: code) ?? code
        return text.prefix(1).uppercased() + text.dropFirst()
    }
    /// Every currency the system can name, sorted by name. `extra` is added when it is not in the common list.
    static func all(including extra: String) -> [CurrencyInfo] {
        var codes = Set(Locale.commonISOCurrencyCodes)
        if extra.count == 3 { codes.insert(extra) }
        return codes.map { CurrencyInfo(code: $0, name: name($0)) }.filter { $0.name != $0.code || $0.code == extra }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Base currency lives in UserDefaults so the free function moneyText can read it off the main actor.
enum Money {
    static var base: String { UserDefaults.standard.string(forKey: "cuadra.base") ?? "DOP" }
    static var symbol: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = base
        formatter.locale = AppLocale.current
        return formatter.currencySymbol ?? base
    }
}

extension Store {
    /// Rates are base units per 1 unit of the currency, so rates[base] is always 1.
    static var currencyCodes: [String] {
        let base = Money.base
        return [base] + rates.keys.filter { $0 != base }.sorted()
    }
    static func setBase(_ code: String) {
        guard let pivot = rates[code], pivot > 0 else { return }
        for key in Array(rates.keys) { rates[key] = (rates[key] ?? 1) / pivot }
        rates[code] = 1
        UserDefaults.standard.set(code, forKey: "cuadra.base")
        persistRates()
    }
    var displayName: String {
        if let name = client.fullName?.trimmingCharacters(in: .whitespaces), !name.isEmpty { return name }
        if isDemo { return tr("Invitado") }
        if let email = client.userEmail, let local = email.split(separator: "@").first, !local.isEmpty { return String(local.prefix(1)).uppercased() + String(local.dropFirst()) }
        return "Cuadra"
    }
    var profileSubtitle: String { isDemo ? tr("Modo demostración") : (client.userEmail ?? "") }
    @discardableResult func updateName(_ name: String) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        client.fullName = trimmed.isEmpty ? nil : trimmed
        objectWillChange.send()
        guard !isDemo else { return true }
        do { try await client.updateProfile(name: trimmed); return true } catch { return false }
    }
    func changePassword(_ password: String) async -> String? {
        do { try await client.updateProfile(password: password); return nil } catch { return error.localizedDescription }
    }
}

struct AvatarBadge: View {
    @Environment(\.cuadraTheme) private var theme
    let name: String
    var size: CGFloat = 40
    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.sora(size: size * 0.42)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [theme.accent, Color(hex: 0x1B4FA3)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(Circle())
    }
}

struct EmptyState: View {
    @Environment(\.cuadraTheme) private var theme
    let icon: String
    let title: String
    let message: String
    var action: String? = nil
    var run: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 28, weight: .semibold)).foregroundStyle(theme.accent)
                .frame(width: 68, height: 68).background(theme.raised).clipShape(Circle())
            Text(LocalizedStringKey(title)).font(.sora(size: 20)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
            Text(LocalizedStringKey(message)).font(.ui(.subheadline)).foregroundStyle(theme.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let action, let run {
                Button(action: run) {
                    Text(LocalizedStringKey(action)).font(.ui(.body, .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 24).frame(height: 48).background(theme.accent).clipShape(Capsule())
                }.buttonStyle(Pressable(scale: 0.96)).padding(.top, 4)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 36).frame(maxWidth: .infinity)
    }
}

struct ProfileView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.base") private var base = "DOP"
    @State private var name = ""
    @State private var savedNote: String?
    @State private var showPassword = false
    @State private var showSettings = false
    @State private var confirmSignOut = false
    @State private var signOutRequest = false

    private var nameChanged: Bool { name.trimmingCharacters(in: .whitespaces) != (store.client.fullName ?? "") }

    var body: some View {
        NavigationStack {
            List {
                hero.listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0)).listRowBackground(Color.clear)
                if !store.isLocal { Section("Perfil") {
                    TextField("Nombre", text: $name).textContentType(.name).textInputAutocapitalization(.words).listRowBackground(RowGlass())
                    if !store.isDemo { LabeledContent("Correo", value: store.client.userEmail ?? "").listRowBackground(RowGlass()) }
                    if nameChanged {
                        Button("Guardar nombre") {
                            Task { savedNote = await store.updateName(name) ? "Nombre guardado" : "No pudimos guardar el nombre." }
                        }.listRowBackground(RowGlass())
                    }
                    if let savedNote { Text(LocalizedStringKey(savedNote)).font(.ui(.footnote)).foregroundStyle(theme.muted).listRowBackground(RowGlass()) }
                } }
                Section("Finanzas") {
                    NavigationLink { CurrencySettingsView() } label: {
                        LabeledContent("Moneda y tasas", value: "\(base) · \(Money.symbol)")
                    }.listRowBackground(RowGlass())
                }
                Section("Cuenta") {
                    if !store.isDemo && !store.isLocal { Button("Cambiar contraseña") { showPassword = true }.listRowBackground(RowGlass()) }
                    Button("Ajustes de la app") { showSettings = true }.listRowBackground(RowGlass())
                }
                Section {
                    if store.isLocal {
                        Button("Crear cuenta o iniciar sesión") { dismiss(); store.wantsSignIn = true }.listRowBackground(RowGlass())
                    } else {
                        Button(LocalizedStringKey(store.isDemo ? "Salir de la demostración" : "Cerrar sesión"), role: .destructive) { confirmSignOut = true }.listRowBackground(RowGlass())
                    }
                }
            }
            .scrollContentBackground(.hidden).background(AuroraBackground())
            .navigationTitle("Perfil").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .onAppear { name = store.client.fullName ?? "" }
            .sheet(isPresented: $showPassword) { ChangePasswordSheet() }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .confirmationDialog(LocalizedStringKey(store.isDemo ? "¿Salir de la demostración?" : "¿Cerrar sesión?"), isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button(LocalizedStringKey(store.isDemo ? "Salir" : "Cerrar sesión"), role: .destructive) { signOutRequest = true }
                Button("Cancelar", role: .cancel) {}
            }
            .signOutFlow(trigger: $signOutRequest) { dismiss() }
        }
    }

    private var hero: some View {
        VStack(spacing: 12) {
            AvatarBadge(name: store.displayName, size: 76)
            VStack(spacing: 3) {
                Text(store.displayName).font(.sora(size: 24)).foregroundStyle(.white)
                Text(store.profileSubtitle).font(.ui(.subheadline)).foregroundStyle(Color(hex: 0xA9BBD6))
            }
        }
        .padding(.vertical, 24).frame(maxWidth: .infinity)
        .heroSurface()
    }
}

struct ChangePasswordSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirm = ""
    @State private var errorText: String?
    @State private var busy = false
    private var valid: Bool { password.count >= 12 && password == confirm }
    private func saveTapped() {
        busy = true
                            Task {
                                errorText = await store.changePassword(password)
                                busy = false
                                if errorText == nil { dismiss() }
                            }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { SecureField("Nueva contraseña", text: $password).textContentType(.newPassword); SecureField("Repite la contraseña", text: $confirm).textContentType(.newPassword) } footer: { Text("Mínimo 12 caracteres.") }.listRowBackground(RowGlass())
                if let errorText { Text(tr(errorText)).foregroundStyle(theme.dangerText).font(.footnote).listRowBackground(RowGlass()) }
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle("Cambiar contraseña").navigationBarTitleDisplayMode(.inline)
            .pinnedAction("Guardar", enabled: !(!valid || busy)) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { saveTapped() }.disabled(!valid || busy)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct CurrencySettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @AppStorage("cuadra.base") private var base = "DOP"
    @State private var rateText: [String: String] = [:]
    @AppStorage(AppLocale.countryKey) private var country = AppLocale.country
    @State private var showCountry = false
    @State private var showAdd = false
    @State private var note: String?
    @State private var refreshing = false
    @State private var refreshFailed = false
    @AppStorage(Store.ratesAutoKey) private var ratesAuto = true
    private var updatedText: String {
        guard let date = Store.ratesUpdated else { return tr("Nunca") }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(AppLanguage.current.locale))
    }

    private var others: [String] { Store.currencyCodes.filter { $0 != base } }
    private func inUse(_ code: String) -> Bool {
        store.accounts.contains { $0.currency == code } || store.debts.contains { $0.currency == code } || store.goals.contains { $0.currency == code }
            || store.transactions.contains { $0.currency == code } || store.recurringItems.contains { $0.currency == code } || store.loans.contains { $0.currency == code }
    }
    private func load() { for code in others { rateText[code] = rateString(Store.rates[code] ?? 0) } }
    private func rateString(_ value: Double) -> String { value == 0 ? "" : String(format: "%g", (value * 10000).rounded() / 10000) }
    private func binding(_ code: String) -> Binding<String> {
        Binding(get: { rateText[code] ?? "" }, set: { text in
            rateText[code] = text
            if let value = typedAmount(text), value > 0 {
                Store.rates[code] = value; Store.markManual(code); Store.persistRates(); store.objectWillChange.send()
            }
        })
    }

    var body: some View {
        List {
            Section {
                Button { showCountry = true } label: {
                    HStack {
                        Text("País").foregroundStyle(theme.ink)
                        Spacer(minLength: 8)
                        Text("\(RegionCatalog.flag(country)) \(RegionCatalog.name(of: country))").foregroundStyle(theme.muted).lineLimit(1)
                    }.frame(minHeight: 44)
                }.listRowBackground(RowGlass())
            } footer: { Text("Define cómo se escriben fechas, números y montos.") }
            Section {
                Picker("Moneda base", selection: Binding(get: { base }, set: { code in
                    Store.setBase(code); base = code; load(); store.objectWillChange.send()
                })) {
                    ForEach(Store.currencyCodes, id: \.self) { code in Text("\(code) · \(CurrencyInfo.name(code))").tag(code) }
                }.listRowBackground(RowGlass())
            } header: { Text("Moneda principal") } footer: { Text("Totales, presupuestos y metas se muestran en esta moneda.") }
            Section {
                ForEach(others, id: \.self) { code in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(code).font(.ui(.body, .semibold)).foregroundStyle(theme.ink)
                            Text(CurrencyInfo.name(code)).font(.ui(.caption)).foregroundStyle(theme.muted)
                        }
                        Spacer()
                        Text("1 \(code) =").font(.ui(.footnote)).foregroundStyle(theme.muted)
                        TextField("0", text: binding(code)).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 76)
                            .padding(.vertical, 6).padding(.horizontal, 8).background(theme.raised).clipShape(RoundedRectangle(cornerRadius: 8))
                        Text(Money.symbol).font(.ui(.footnote)).foregroundStyle(theme.muted)
                    }.listRowBackground(RowGlass())
                }
                .onDelete { offsets in
                    for index in offsets {
                        let code = others[index]
                        if inUse(code) { note = "Esa moneda tiene cuentas o movimientos. Cámbialos antes de quitarla." } else { Store.rates[code] = nil; Store.persistRates(); store.objectWillChange.send() }
                    }
                    load()
                }
                Button { showAdd = true } label: { Label("Agregar moneda", systemImage: "plus.circle.fill") }.listRowBackground(RowGlass())
            } header: { Text("Tasas de cambio") } footer: { Text("Escribe cuánto vale 1 unidad de cada moneda. Una tasa que escribes tú no se reemplaza al actualizar.") }
            Section {
                LabeledContent("Última actualización", value: updatedText)
                Button { Task { refreshing = true; refreshFailed = !(await store.refreshRates()); refreshing = false; load() } } label: {
                    HStack { Text(refreshing ? "Actualizando" : "Actualizar ahora"); if refreshing { Spacer(); ProgressView() } }
                }.disabled(refreshing)
                if !Store.manualRates.isEmpty {
                    Button("Volver a tasas automáticas") { Store.manualRates = []; Task { refreshing = true; refreshFailed = !(await store.refreshRates()); refreshing = false; load() } }.disabled(refreshing)
                }
                Toggle("Actualizar cada día", isOn: $ratesAuto)
                if refreshFailed { Text("No pudimos actualizar. Revisa tu conexión.").font(.ui(.footnote)).foregroundStyle(theme.dangerText) }
            } header: { Text("Actualización automática") } footer: { Text("Tasas de referencia de ExchangeRate-API (open.er-api.com). Solo se envía el código de tu moneda principal, ningún dato tuyo.") }.listRowBackground(RowGlass())
        }
        .scrollContentBackground(.hidden).background(AuroraBackground())
        .dismissKeyboardOnScroll()
        .navigationTitle("Moneda y tasas").navigationBarTitleDisplayMode(.inline)
        .onAppear { load() }
        .sheet(isPresented: $showAdd, onDismiss: { load() }) { AddCurrencySheet() }
        .sheet(isPresented: $showCountry) { CountryPickerSheet(selection: $country) }
        .onChange(of: country) { _, _ in store.objectWillChange.send() }
        .alert("Moneda en uso", isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } })) { Button("OK") { note = nil } } message: { Text(LocalizedStringKey(note ?? "")) }
    }
}

struct AddCurrencySheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var rateText = ""
    private var available: [CurrencyInfo] { CurrencyInfo.all(including: "").filter { Store.rates[$0.code] == nil } }
    private var rate: Double { typedAmount(rateText).flatMap { $0 > 0 ? $0 : nil } ?? 0 }
    private func saveTapped() {
        Store.rates[code] = rate; Store.markManual(code); Store.persistRates(); store.objectWillChange.send(); dismiss()
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Moneda", selection: $code) { ForEach(available) { Text("\($0.code) · \(CurrencyInfo.name($0.code))").tag($0.code) } }
                    HStack { Text("1 \(code) ="); TextField("0", text: $rateText).keyboardType(.decimalPad).multilineTextAlignment(.trailing); Text(Money.symbol) }
                } footer: { Text("Escribe el valor actual de 1 unidad en tu moneda principal.") }.listRowBackground(RowGlass())
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle("Agregar moneda").navigationBarTitleDisplayMode(.inline)
            .onAppear { if code.isEmpty { code = available.first?.code ?? "" } }
            .pinnedAction("Guardar", enabled: !(code.isEmpty || rate <= 0)) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { saveTapped() }.disabled(code.isEmpty || rate <= 0)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// One-time prompt for accounts created before names existed.
struct NamePromptSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.namePrompted") private var prompted = false
    @State private var name = ""
    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
    var body: some View {
        VStack(spacing: 16) {
            AvatarBadge(name: trimmed.isEmpty ? "C" : trimmed, size: 72).padding(.top, 28)
            Text("¿Cómo te llamamos?").font(.sora(size: 26)).foregroundStyle(theme.ink)
            Text("Tu nombre aparece en el inicio y en tu perfil.").font(.ui(.subheadline)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
            TextField("Tu nombre", text: $name).textContentType(.name).textInputAutocapitalization(.words).font(.ui(.body))
                .padding(.horizontal, 14).frame(minHeight: 52)
                .glass(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Button {
                Task { await store.updateName(trimmed); prompted = true; dismiss() }
            } label: {
                Text("Continuar").font(.ui(.body, .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 52)
                    .glass(RoundedRectangle(cornerRadius: 16, style: .continuous), tint: trimmed.isEmpty ? theme.accent.opacity(0.35) : theme.accent, interactive: true)
            }.buttonStyle(Pressable(scale: 0.97)).disabled(trimmed.isEmpty)
            Button("Ahora no") { prompted = true; dismiss() }.font(.ui(.subheadline, .semibold)).foregroundStyle(theme.muted)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).background(AuroraBackground())
        .presentationDetents([.medium]).presentationBackground { AuroraBackground() }
        .onDisappear { prompted = true }
    }
}
