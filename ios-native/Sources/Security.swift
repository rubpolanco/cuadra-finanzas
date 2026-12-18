import SwiftUI
import LocalAuthentication

@MainActor
final class AppLock: ObservableObject {
    static let key = "cuadra.lock"
    @Published var locked: Bool
    private var prompting = false
    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.key) }
    init() { locked = UserDefaults.standard.bool(forKey: Self.key) }

    func lockIfNeeded() { if enabled { locked = true } }

    func unlock() async {
        guard locked, !prompting else { return }
        prompting = true; defer { prompting = false }
        let context = LAContext()
        var error: NSError?
        // Without a device passcode nothing can protect the app, so do not trap the user.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { locked = false; return }
        if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Desbloquea Cuadra para ver tus finanzas")) == true { locked = false }
    }
}

struct LockView: View {
    @Environment(\.cuadraTheme) var theme
    let onUnlock: () -> Void
    var body: some View {
        ZStack {
            theme.navy.ignoresSafeArea()
            VStack(spacing: 18) {
                Image("BrandMark").resizable().aspectRatio(contentMode: .fit).frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 18))
                Text("Cuadra está bloqueada").font(.ui(.title3, .semibold)).foregroundStyle(.white)
                Button(action: onUnlock) {
                    Label("Desbloquear", systemImage: "faceid").font(.ui(.headline)).padding(.horizontal, 22).frame(minHeight: 48).background(theme.accent).foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }
}
