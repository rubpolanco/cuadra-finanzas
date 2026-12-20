import SwiftUI

/// First launch: where you are and which currency you count in. Everything can be changed later in Settings.
struct RegionSetupView: View {
    var onDone: () -> Void
    @Environment(\.cuadraTheme) private var theme
    @AppStorage("cuadra.lang") private var langRaw = AppLanguage.current.rawValue
    @State private var country = RegionCatalog.suggestedCountry()
    @State private var currency = RegionCatalog.currency(for: RegionCatalog.suggestedCountry()) ?? "USD"
    @State private var picking = false
    /// 0 country and currency, 1 language. Same values are saved at the end as before.
    @State private var step = UserDefaults.standard.integer(forKey: "cuadra.setupStep") == 1 ? 1 : 0 // launch argument for screenshots

    private var language: AppLanguage { AppLanguage(rawValue: langRaw) ?? .english }

    var body: some View {
        ZStack {
            HeroBackground().ignoresSafeArea()
            GeometryReader { geo in
            ScrollView {
                VStack(spacing: 24) {
                    Spacer(minLength: 0)
                    CuadraMark(size: 72, tile: true).padding(.top, 32)
                    VStack(spacing: 8) {
                        Text("Bienvenido a Cuadra").font(.sora(size: 30)).foregroundStyle(.white).multilineTextAlignment(.center)
                        Text(LocalizedStringKey(step == 0 ? "Elige tu país y tu moneda para empezar. Puedes cambiarlos después en Ajustes." : "Elige el idioma de la app. Puedes cambiarlo después en Ajustes."))
                            .font(.ui(.subheadline)).foregroundStyle(Color(hex: 0xC4D3EA)).multilineTextAlignment(.center)
                    }
                    VStack(spacing: 0) {
                        if step == 0 {
                        row("País") {
                            Button { picking = true } label: {
                                HStack(spacing: 8) {
                                    Text(RegionCatalog.flag(country)); Text(RegionCatalog.name(of: country, language: language)).lineLimit(1)
                                    Image(systemName: "chevron.up.chevron.down").font(.footnote)
                                }.foregroundStyle(.white)
                            }
                            .accessibilityLabel(Text("País")).accessibilityValue(RegionCatalog.name(of: country, language: language))
                        }
                        Divider().overlay(.white.opacity(0.18))
                        row("Moneda principal") {
                            Picker("Moneda principal", selection: $currency) {
                                ForEach(CurrencyInfo.all(including: currency)) { Text("\($0.code) · \($0.name)").tag($0.code) }
                            }.pickerStyle(.menu).tint(.white)
                        }
                        } else {
                        row("Idioma") {
                            Picker("Idioma", selection: $langRaw) { ForEach(AppLanguage.allCases) { Text($0.label).tag($0.rawValue) } }
                                .pickerStyle(.segmented).frame(maxWidth: 190)
                        }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 4)
                    .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.16)))
                    if step == 0 {
                        Text("Los totales, presupuestos y metas se muestran en tu moneda principal. Otras monedas se agregan con su tasa de cambio.")
                            .font(.ui(.footnote)).foregroundStyle(Color(hex: 0xA9BBD6)).multilineTextAlignment(.center)
                    }
                    HStack(spacing: 8) {
                        ForEach(0..<2, id: \.self) { index in
                            Capsule().fill(.white.opacity(index == step ? 0.95 : 0.35)).frame(width: index == step ? 22 : 8, height: 8)
                        }
                    }
                    .animation(.snappy, value: step)
                    .accessibilityElement(children: .ignore).accessibilityLabel(trf("Paso %lld de %lld", step + 1, 2))
                    Button { if step == 0 { withAnimation(.snappy) { step = 1 } } else { finish() } } label: { Text(LocalizedStringKey(step == 0 ? "Siguiente" : "Continuar")).font(.ui(.headline)).frame(maxWidth: .infinity, minHeight: 48) }
                        .glassButton(prominent: true).tint(theme.orange)
                    if step == 1 {
                        Button { withAnimation(.snappy) { step = 0 } } label: { Text("Atrás").font(.ui(.subheadline, .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 44) }
                    }
                    Spacer(minLength: 0)
                }
                // Centers the form on tall screens instead of leaving the lower third empty.
                .padding(.horizontal, 24).padding(.bottom, 32).frame(maxWidth: 520).frame(minHeight: geo.size.height).frame(maxWidth: .infinity)
            }
            }
        }
        .sheet(isPresented: $picking) {
            CountryPickerSheet(selection: $country, language: language)
        }
        .onChange(of: country) { _, code in if let value = RegionCatalog.currency(for: code) { currency = value } }
    }

    private func row<V: View>(_ title: LocalizedStringKey, @ViewBuilder _ value: () -> V) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.ui(.body)).foregroundStyle(.white)
            Spacer(minLength: 8)
            value()
        }.frame(minHeight: 52)
    }

    private func finish() {
        let defaults = UserDefaults.standard
        defaults.set(country, forKey: AppLocale.countryKey)
        defaults.set(langRaw, forKey: "cuadra.lang")
        Store.configureBase(currency)
        defaults.set(true, forKey: AppLocale.setupKey)
        Diagnostics.shared.record("setup_done", ["country": country, "currency": currency])
        Haptics.success()
        onDone()
    }
}

/// Searchable list of countries, each with its currency.
struct CountryPickerSheet: View {
    @Binding var selection: String
    var language: AppLanguage = .current
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cuadraTheme) private var theme
    @State private var query = ""
    @State private var entries: [RegionCatalog.Entry] = []

    private var shown: [RegionCatalog.Entry] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return entries }
        return entries.filter { $0.name.localizedCaseInsensitiveContains(text) || $0.currency.localizedCaseInsensitiveContains(text) }
    }

    var body: some View {
        NavigationStack {
            List(shown) { entry in
                Button { selection = entry.code; dismiss() } label: {
                    HStack(spacing: 12) {
                        Text(entry.flag).font(.title2)
                        Text(entry.name).foregroundStyle(theme.ink)
                        Spacer(minLength: 8)
                        Text(entry.currency).font(.ui(.footnote)).foregroundStyle(theme.muted)
                        if entry.code == selection { Image(systemName: "checkmark").foregroundStyle(theme.accent).accessibilityLabel(Text("Seleccionado")) }
                    }.frame(minHeight: 44)
                }
                .listRowBackground(RowGlass())
            }
            .scrollContentBackground(.hidden).background(AuroraBackground())
            .searchable(text: $query, prompt: Text("Buscar país"))
            .navigationTitle("Elige tu país").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
            .task { if entries.isEmpty { entries = RegionCatalog.entries(language: language) } }
        }
    }
}
