import SwiftUI

/// Step-by-step setup for logging an expense with a double tap on the back of the phone.
/// iOS lets an app open the Shortcuts app and the Settings app, but not the Back Tap screen, so that step is manual.
struct BackTapGuideView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.openURL) private var openURL

    private enum Test: Equatable { case idle, running, saved(String), failed(String) }
    @State private var test = Test.idle
    @State private var testedMerchant: String?

    private static let testNote = "Prueba de Toque trasero"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Anota un gasto con dos toques en la parte trasera del teléfono, sin abrir la app. Toma un minuto.")
                    .font(.ui(.subheadline)).foregroundStyle(theme.muted)
                step(1, "Crea el atajo", "En Atajos, toca + y agrega la acción Anotar gasto sin abrir de Cuadra. Ponle un nombre y guárdalo.") {
                    Button { open("shortcuts://create-shortcut") } label: { Label("Abrir Atajos", systemImage: "square.stack.3d.up.fill") }
                }
                step(2, "Abre Toque trasero", "En Ajustes entra en Accesibilidad, luego Tocar y al final Toque trasero. iOS no permite abrir esa pantalla desde la app.") {
                    Button { open(UIApplication.openSettingsURLString) } label: { Label("Abrir Ajustes", systemImage: "gearshape.fill") }
                }
                step(3, "Elige el atajo", "Toca Doble toque y selecciona el atajo que creaste. Para ingresos, crea otro con Anotar ingreso sin abrir y úsalo en Triple toque.") { EmptyView() }
                testStep
                troubleshooting
            }
            .padding(16)
        }
        .background(AuroraBackground())
        .navigationTitle("Toque trasero")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func open(_ string: String) { if let url = URL(string: string) { openURL(url) } }

    private func step<Content: View>(_ number: Int, _ title: LocalizedStringKey, _ detail: LocalizedStringKey, @ViewBuilder button: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(number)").font(.sora(size: 15, .semibold)).foregroundStyle(.white).frame(width: 28, height: 28).background(theme.accent, in: Circle()).accessibilityHidden(true)
                Text(title).font(.ui(.headline)).foregroundStyle(theme.ink)
            }
            Text(detail).font(.ui(.subheadline)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            button().buttonStyle(.glass).frame(minHeight: 44)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
        .accessibilityElement(children: .contain)
    }

    private var testStep: some View {
        step(4, "Pruébalo", "Esto guarda un gasto de prueba de 1 peso, como lo haría el atajo, y muestra la confirmación. Después puedes borrarlo.") {
            VStack(alignment: .leading, spacing: 10) {
                Button { Task { await runTest() } } label: { Label("Anotar gasto de prueba", systemImage: "checkmark.seal.fill") }.disabled(test == .running)
                switch test {
                case .saved(let text):
                    Text(text).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                    Button { Task { await deleteTest() } } label: { Label("Borrar la prueba", systemImage: "trash") }
                case .failed(let text):
                    Text(text).font(.ui(.subheadline)).foregroundStyle(theme.dangerText)
                default: EmptyView()
                }
            }
        }
    }

    private var troubleshooting: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Si no funciona").font(.ui(.headline)).foregroundStyle(theme.ink)
            Label("El teléfono debe estar desbloqueado.", systemImage: "lock.open.fill")
            Label("Toque trasero está disponible desde el iPhone 8.", systemImage: "iphone.gen2")
            Label("El atajo debe estar en tu biblioteca de Atajos para aparecer en la lista de Toque trasero.", systemImage: "square.stack.3d.up")
            Label("Una funda gruesa puede impedir que el teléfono detecte el toque. Prueba sin funda.", systemImage: "iphone.gen3.radiowaves.left.and.right")
        }
        .font(.ui(.subheadline)).foregroundStyle(theme.muted).labelStyle(.titleAndIcon)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
    }

    private func runTest() async {
        test = .running
        switch await QuickLog.record(amount: 1, description: tr(Self.testNote), account: nil, income: false, in: store) {
        case .saved(let merchant, let category):
            testedMerchant = merchant
            Haptics.success()
            test = .saved(trf("Gasto guardado: %@ en %@", merchant, tr(category)))
        case .invalid: Haptics.failure(); test = .failed(tr("Revisa el monto y la descripción."))
        case .notReady: Haptics.failure(); test = .failed(tr("Abre Cuadra una vez e inicia sesión para anotar desde aquí."))
        }
    }

    private func deleteTest() async {
        if let name = testedMerchant, let tx = store.transactions.first(where: { $0.merchant == name }) { await store.deleteTransaction(tx); store.persist() }
        test = .idle
    }
}
