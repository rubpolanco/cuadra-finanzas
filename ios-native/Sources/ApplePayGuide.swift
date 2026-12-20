import SwiftUI

/// Setup for logging every Apple Pay payment by itself, through a Shortcuts automation that runs when a Wallet card is used.
/// The automation lives in Shortcuts, so the app can only open Shortcuts and explain the steps.
struct ApplePayGuideView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.openURL) private var openURL

    private enum Test: Equatable { case idle, running, saved(String), failed(String) }
    @State private var test = Test.idle
    @State private var testedMerchant: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Cada pago con Apple Pay se anota solo, con el comercio y el monto. Se configura una vez en Atajos.")
                    .font(.ui(.subheadline)).foregroundStyle(theme.muted)
                GuideStepCard(number: 1, title: "Abre Atajos", detail: "Ve a la pestaña Automatización y toca +.") {
                    Button { if let url = URL(string: "shortcuts://") { openURL(url) } } label: { Label("Abrir Atajos", systemImage: "square.stack.3d.up.fill") }
                }
                GuideStepCard(number: 2, title: "Elige Transacción", detail: "Selecciona Transacción, marca las tarjetas de Wallet que quieres seguir y toca Siguiente.") { EmptyView() }
                GuideStepCard(number: 3, title: "Agrega la acción de Cuadra", detail: "Agrega Anotar pago de Apple Pay. En Monto pon el monto de la entrada del atajo, en Comercio el comercio y en Tarjeta el nombre de la tarjeta.") { EmptyView() }
                GuideStepCard(number: 4, title: "Ejecutar inmediatamente", detail: "Elige Ejecutar inmediatamente y apaga Notificar cuando se ejecute. Así el pago se anota sin que tengas que confirmar.") { EmptyView() }
                testStep
                notes
            }
            .padding(16)
        }
        .background(AuroraBackground())
        .navigationTitle("Pagos con Apple Pay")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var testStep: some View {
        GuideStepCard(number: 5, title: "Pruébalo", detail: "Esto guarda un pago de prueba de 1.00, como lo haría la automatización, y muestra la confirmación. Después puedes borrarlo.") {
            VStack(alignment: .leading, spacing: 10) {
                Button { Task { await runTest() } } label: { Label("Anotar pago de prueba", systemImage: "checkmark.seal.fill") }.disabled(test == .running)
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

    private var notes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ten en cuenta").font(.ui(.headline)).foregroundStyle(theme.ink)
            Label("Se anota en tu moneda principal aunque pagues en otra.", systemImage: "dollarsign.arrow.circlepath")
            Label("Los reembolsos no se anotan.", systemImage: "arrow.uturn.backward")
            Label("Si anotas el mismo pago a mano, quedará duplicado.", systemImage: "doc.on.doc")
            Label("El teléfono debe estar desbloqueado, algo que ya ocurre al pagar.", systemImage: "lock.open.fill")
        }
        .font(.ui(.subheadline)).foregroundStyle(theme.muted).labelStyle(.titleAndIcon)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
    }

    private func runTest() async {
        test = .running
        switch await QuickLog.record(amount: 1, description: tr("Prueba de Apple Pay"), account: nil, income: false, in: store) {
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
