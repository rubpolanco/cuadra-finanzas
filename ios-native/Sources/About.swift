import SwiftUI

enum AppInfo {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1" }
    static var year: Int { Calendar.current.component(.year, from: Date()) }
}

struct AboutContent: View {
    @Environment(\.cuadraTheme) private var theme
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    CuadraMark(size: 88, tile: true)
                    Text("Cuadra").font(.sora(size: 32))
                    Text("Tu dinero, en orden").font(.ui(.subheadline)).foregroundStyle(theme.muted)
                    Text("Versión \(AppInfo.version) · Compilación \(AppInfo.build)").font(.ui(.footnote, .medium)).monospacedDigit().padding(.horizontal, 12).padding(.vertical, 6).background(theme.raised).clipShape(Capsule())
                }
                .padding(.top, 8)
                VStack(spacing: 14) {
                    Image("TechConnectLogo").resizable().scaledToFit().frame(height: 170).accessibilityLabel("Tech Connect")
                    Text("Cuadra es un producto de Tech Connect DR.").font(.ui(.subheadline)).foregroundStyle(Color(hex: 0x41536E)).multilineTextAlignment(.center)
                }
                .padding(20).frame(maxWidth: .infinity).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
                VStack(spacing: 0) {
                    linkRow("Sitio web", "globe", "https://www.techconnectdr.com")
                    Divider().padding(.leading, 52)
                    linkRow("Ayuda en línea", "questionmark.circle", "https://cuadra.techconnectdr.com/soporte/")
                    Divider().padding(.leading, 52)
                    linkRow("Soporte", "envelope", "mailto:info@techconnectdr.com")
                    Divider().padding(.leading, 52)
                    linkRow("Política de privacidad", "lock.shield", "https://cuadra.techconnectdr.com/privacidad/")
                }
                .glassCard(16)
                Text("© \(String(AppInfo.year)) Tech Connect DR. Todos los derechos reservados.").font(.ui(.caption)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
            }
            .padding(16)
        }
        .background(AuroraBackground())
        .navigationTitle("Acerca de")
        .navigationBarTitleDisplayMode(.inline)
    }
    private func linkRow(_ title: String, _ icon: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.accent).frame(width: 24)
                Text(LocalizedStringKey(title)).font(.ui(.body)).foregroundStyle(theme.ink)
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.muted)
            }
            .padding(.horizontal, 16).frame(minHeight: 52)
        }
    }
}

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            AboutContent().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        }
    }
}
