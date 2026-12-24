import SwiftUI

struct HomeCardSettingsSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Binding var paycheckPlacement: HomePaycheckPlacement

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Ubicación del pago", selection: $paycheckPlacement) {
                        ForEach(HomePaycheckPlacement.allCases) { placement in
                            Text(LocalizedStringKey(placement.title)).tag(placement)
                        }
                    }
                    .onChange(of: paycheckPlacement) { _, next in
                        HomeCardPreferences.save(next, uid: store.activeUid)
                    }
                } header: {
                    Text("Tarjetas del inicio")
                } footer: {
                    Text("Puedes mover el pago al final o ocultarlo. Tus datos del plan permanecen guardados.")
                }
            }
            .navigationTitle("Ajustar inicio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Listo") { dismiss() } } }
        }
    }
}
