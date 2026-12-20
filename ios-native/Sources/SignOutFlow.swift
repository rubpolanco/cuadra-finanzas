import SwiftUI

/// Sign out that first uploads what is waiting, and asks before throwing away what could not be uploaded.
/// Set `trigger` to true to start it; `onDone` runs right before the data is removed.
struct SignOutFlow: ViewModifier {
    @EnvironmentObject var store: Store
    @Binding var trigger: Bool
    var onDone: () -> Void = {}
    @State private var unsynced = 0
    @State private var warn = false

    func body(content: Content) -> some View {
        content
            .onChange(of: trigger) { _, start in
                guard start else { return }
                trigger = false
                Task {
                    let left = await store.unsyncedAfterFlush()
                    if left == 0 { onDone(); store.signOutAll() } else { unsynced = left; warn = true }
                }
            }
            .confirmationDialog("Hay cambios sin subir", isPresented: $warn, titleVisibility: .visible) {
                Button("Cerrar sesión y perderlos", role: .destructive) { onDone(); store.signOutAll() }
                Button("Cancelar", role: .cancel) {}
            } message: { Text(trf("%lld cambios no se han subido a tu cuenta. Si cierras sesión se borran de este teléfono.", unsynced)) }
    }
}

extension View {
    func signOutFlow(trigger: Binding<Bool>, onDone: @escaping () -> Void = {}) -> some View { modifier(SignOutFlow(trigger: trigger, onDone: onDone)) }
}
