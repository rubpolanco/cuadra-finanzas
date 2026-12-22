import SwiftUI
import LocalAuthentication

@MainActor
final class AppLock: ObservableObject {
    static let key = "cuadra.lock"
    @Published var locked: Bool
    private var prompting = false
    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.key) }
    /// The running lock, so an export can refuse while the app is locked.
    static weak var live: AppLock?
    init() { locked = UserDefaults.standard.bool(forKey: Self.key); Self.live = self }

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

/// The lock screen in its own window above everything. A SwiftUI overlay sits under any open sheet, so a sheet left open
/// stayed readable in the app switcher and after returning without Face ID.
@MainActor
final class LockWindow {
    static let shared = LockWindow()
    private var window: UIWindow?
    func set(visible: Bool, theme: CuadraTheme, onUnlock: @escaping () -> Void) {
        guard visible else { window?.isHidden = true; window = nil; return }
        guard window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let shield = UIWindow(windowScene: scene)
        shield.windowLevel = .alert + 1
        shield.rootViewController = UIHostingController(rootView: LockView(onUnlock: onUnlock).environment(\.cuadraTheme, theme))
        shield.isHidden = false
        window = shield
    }
}

struct LockView: View {
    @Environment(\.cuadraTheme) var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onUnlock: () -> Void
    @State private var breathing = false
    var body: some View {
        ZStack {
            theme.navy.ignoresSafeArea()
            Circle()
                .fill(theme.accent.opacity(0.18))
                .frame(width: 280, height: 280)
                .blur(radius: 36)
                .scaleEffect(breathing ? 1.08 : 0.92)
                .opacity(breathing ? 0.85 : 0.55)
            VStack(spacing: 20) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.12), lineWidth: 1)
                    Circle().stroke(theme.accent.opacity(0.58), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [7, 11]))
                        .rotationEffect(.degrees(breathing ? 360 : 0))
                    CuadraMark(size: 80, tile: true)
                }
                .frame(width: 132, height: 132)
                .scaleEffect(breathing ? 1.02 : 0.98)
                Text("Cuadra está bloqueada").font(.ui(.title3, .semibold)).foregroundStyle(.white)
                Button(action: onUnlock) {
                    Label("Desbloquear", systemImage: "faceid").font(.ui(.headline)).padding(.horizontal, 22).frame(minHeight: 48)
                }
                .foregroundStyle(.white)
                .glass(RoundedRectangle(cornerRadius: 14, style: .continuous), tint: theme.accent, interactive: true, solid: theme.accent)
                .accessibilityHint(tr("Usa Face ID, Touch ID o el código del dispositivo"))
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) { breathing = true }
        }
    }
}
