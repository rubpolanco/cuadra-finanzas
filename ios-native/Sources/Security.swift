import SwiftUI
import LocalAuthentication

@MainActor
final class AppLock: ObservableObject {
    static let key = "cuadra.lock"
    @Published var locked: Bool
    private var prompting = false
    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.key) }
    init() { locked = UserDefaults.standard.bool(forKey: Self.key) }

    /// Asks for Face ID, Touch ID or the passcode once. False when it fails or the phone has no passcode.
    static func confirm(_ reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true
    }

    private var leftAt: Date?

    func didLeave() { leftAt = Date() }
    /// Back from the background: lock unless the grace time chosen in Settings has not run out.
    func lockOnReturn() {
        guard enabled else { return }
        if LockGrace.shouldLock(leftAt: leftAt, now: Date(), grace: UserDefaults.standard.integer(forKey: LockGrace.key)) { locked = true }
    }

    func unlock() async {
        guard locked, !prompting else { return }
        prompting = true; defer { prompting = false }
        let context = LAContext()
        var error: NSError?
        // Without a device passcode nothing can protect the app, so do not trap the user.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { locked = false; return }
        if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: tr("Desbloquea Cuadra para ver tus finanzas"))) == true { locked = false }
    }
}

struct LockView: View {
    @Environment(\.cuadraTheme) var theme
    let onUnlock: () -> Void
    var body: some View {
        ZStack {
            theme.navy.ignoresSafeArea()
            VStack(spacing: 18) {
                CuadraMark(size: 80, tile: true)
                Text("Cuadra está bloqueada").font(.ui(.title3, .semibold)).foregroundStyle(.white)
                Button(action: onUnlock) {
                    Label("Desbloquear", systemImage: "faceid").font(.ui(.headline)).padding(.horizontal, 22).frame(minHeight: 48).background(theme.accent).foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }
}
