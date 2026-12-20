import SwiftUI

/// Shown after signing in when data from local-only mode is still on this iPhone.
struct LocalOfferSheet: View {
    let offer: LocalOffer
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "iphone.and.arrow.forward").font(.system(size: 44, weight: .semibold)).foregroundStyle(theme.accent).padding(.top, 28)
            Text("¿Subir tus datos de este iPhone?").font(.sora(size: 22)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
            Text(trf("Encontramos %lld movimientos y %lld cuentas guardados sin cuenta (%lld filas en total). Si los subes, se agregan a tu cuenta. Si no, se quedan en este iPhone.", offer.transactions, offer.accounts, offer.total))
                .font(.ui(.body)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
            Spacer(minLength: 8)
            Button {
                busy = true
                Task { await store.uploadLocalData(); busy = false; dismiss() }
            } label: {
                ZStack {
                    Text("Subir a mi cuenta").font(.ui(.body, .semibold)).opacity(busy ? 0 : 1)
                    if busy { ProgressView().tint(.white) }
                }.frame(maxWidth: .infinity).frame(height: 54).foregroundStyle(.white)
                    .glass(RoundedRectangle(cornerRadius: 16, style: .continuous), tint: theme.accent, interactive: true)
            }.buttonStyle(.plain).disabled(busy)
            Button("Ahora no") { store.localOffer = nil; dismiss() }.font(.ui(.body, .semibold)).foregroundStyle(theme.accent).frame(height: 44)
        }
        .padding(.horizontal, 24).padding(.bottom, 20)
        .background(theme.paper.ignoresSafeArea())
        .presentationDetents([.medium])
    }
}
